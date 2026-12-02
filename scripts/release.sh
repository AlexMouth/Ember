#!/bin/zsh
# Builds a universal Ember.app and packages dist/Ember-<version>.dmg, .zip, .zip.sig and .zip.sha256.
# Usage: VERSION=0.5.0 ./scripts/release.sh
#
# Upload the four files to the GitHub release. The in-app updater refuses a ZIP whose
# Ember-<version>.zip.sig asset is missing or is not signed by the release key
# (scripts/sign_update.swift, key in ~/.config/ember/update-signing.key). The .sha256 is
# only for people checking a manual download.
#
# Optional notarization (needs a Developer ID): set SIGN_IDENTITY (see build_app.sh) and
# NOTARY_PROFILE, a keychain profile created once with
#   xcrun notarytool store-credentials <profile> --apple-id <id> --team-id <team>
# The app and the DMG are then both notarized, stapled and checked.
#
# The app is assembled and signed in a temp dir: iCloud/File Provider folders (e.g. ~/Documents)
# add xattrs that invalidate the code signature.
set -euo pipefail
cd "$(dirname "$0")/.."
DEFAULT_VERSION=$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//' || true)
export VERSION=${VERSION:-${DEFAULT_VERSION:-0.0.0}}
SIGN_IDENTITY=${SIGN_IDENTITY:--}
NOTARY_PROFILE=${NOTARY_PROFILE:-}
# Checked first: otherwise Apple refuses the app only after the whole build.
if [[ -n "$NOTARY_PROFILE" ]]; then
  if [[ "$SIGN_IDENTITY" != "Developer ID Application: "* ]]; then
    echo "NOTARY_PROFILE needs SIGN_IDENTITY=\"Developer ID Application: Name (TEAMID)\"." >&2
    exit 1
  fi
  if [[ "$(security find-identity -v -p codesigning)" != *"\"$SIGN_IDENTITY\""* ]]; then
    echo "This signing identity is not in the keychain: $SIGN_IDENTITY" >&2
    exit 1
  fi
fi
# Refuses to package code the CI has not passed: a clean tree, pushed, and a green "Tests" run
# for this exact commit. SKIP_CI_CHECK=1 skips it (e.g. without network or without gh).
if [[ "${SKIP_CI_CHECK:-}" != 1 ]]; then
  if [[ -n "$(git status --porcelain)" ]]; then
    echo "Uncommitted changes: commit them and wait for the CI first." >&2
    exit 1
  fi
  HEAD_SHA=$(git rev-parse HEAD)
  CI=$(gh run list --commit "$HEAD_SHA" --workflow Tests --json status,conclusion \
       --jq 'map(select(.status == "completed")) | .[0].conclusion // "none"') || {
    echo "Could not ask GitHub for the CI result (gh missing or offline). SKIP_CI_CHECK=1 to go on anyway." >&2
    exit 1
  }
  if [[ "$CI" != success ]]; then
    echo "The CI is not green for $HEAD_SHA (result: $CI). Push, wait for the Tests run, then try again." >&2
    exit 1
  fi
fi
# Sends a file to Apple and fails unless it is accepted.
notarize() {
  xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait | tee "$WORK/notary.log"
  if ! grep -q "status: Accepted" "$WORK/notary.log"; then
    echo "Not notarized: $1. Details: xcrun notarytool log <id> --keychain-profile $NOTARY_PROFILE" >&2
    return 1
  fi
}
export SIGN_IDENTITY
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
export BUILD_DIR=$WORK/build
ARCHS="arm64 x86_64" ./scripts/build_app.sh
APP=$WORK/dmg/Ember.app
mkdir -p "$WORK/dmg" dist
ditto --norsrc --noextattr "$BUILD_DIR/Ember.app" "$APP"
codesign --verify --deep --strict "$APP"
ZIP=dist/Ember-$VERSION.zip
DMG=dist/Ember-$VERSION.dmg
if [[ -n "$NOTARY_PROFILE" ]]; then
  ditto -c -k --keepParent "$APP" "$WORK/notarize.zip"
  notarize "$WORK/notarize.zip"
  xcrun stapler staple "$APP"
  xcrun stapler validate "$APP"
  spctl --assess --type execute --verbose "$APP"
fi
rm -f "$DMG" "$ZIP" "$ZIP.sha256" "$ZIP.sig"
ln -s /Applications "$WORK/dmg/Applications"
hdiutil create -volname "Ember" -srcfolder "$WORK/dmg" -fs APFS -ov -format UDZO "$DMG" >/dev/null
if [[ "$SIGN_IDENTITY" != "-" ]]; then
  codesign --timestamp --sign "$SIGN_IDENTITY" "$DMG"
fi
if [[ -n "$NOTARY_PROFILE" ]]; then
  notarize "$DMG"
  xcrun stapler staple "$DMG"
  xcrun stapler validate "$DMG"
  spctl --assess --type open --context context:primary-signature --verbose "$DMG"
fi
ditto -c -k --norsrc --noextattr --keepParent "$APP" "$ZIP"
swiftc -O scripts/sign_update.swift -o "$WORK/sign_update"
"$WORK/sign_update" sign "$ZIP"
"$WORK/sign_update" verify "$ZIP"
(cd dist && shasum -a 256 "Ember-$VERSION.zip" > "Ember-$VERSION.zip.sha256" && shasum -a 256 -c "Ember-$VERSION.zip.sha256")
ls -la dist
