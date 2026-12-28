#!/bin/zsh
# Checks a built Ember.app: right architecture, and right cost for a made-up log.
# Usage: ./scripts/check_app.sh <path to Ember.app>
set -euo pipefail
APP=$1
ARCHS=" $(lipo -archs "$APP/Contents/MacOS/Ember") "
echo "Architectures:$ARCHS"
[[ "$ARCHS" == " arm64 " ]]
# The cost, 1 M input tokens at $3, is only right if the app finds its price table.
export CFFIXED_USER_HOME=$(mktemp -d)
trap 'rm -rf "$CFFIXED_USER_HOME"' EXIT
mkdir -p "$CFFIXED_USER_HOME/.claude/projects/demo"
echo '{"type":"assistant","timestamp":"2026-11-20T10:00:00Z","cwd":"/demo","sessionId":"s","requestId":"r","message":{"id":"m","model":"claude-sonnet-4-5","usage":{"input_tokens":1000000,"output_tokens":0}}}' > "$CFFIXED_USER_HOME/.claude/projects/demo/s.jsonl"
OUT=$("$APP/Contents/MacOS/Ember" --dump)
echo "$OUT"
[[ "$OUT" == *'cost=$3.00'* ]]
