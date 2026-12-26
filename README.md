<div align="center">

<img src="assets/icon-1024.png" width="112" alt="Ember logo">

# Ember

**The real cost of your AI coding tools, in your Mac's menu bar.**

Live quotas · API-equivalent spend · projections · 100% local

[![Latest release](https://img.shields.io/github/v/release/AlexMouth/Ember?label=version&color=F97316)](https://github.com/AlexMouth/Ember/releases/latest)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-111111?logo=apple)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-M1%2B-555555)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![100% local](https://img.shields.io/badge/data-100%25%20local-22C55E)

**English** · [Français](README.fr.md)

### [⬇︎ Download Ember](https://github.com/AlexMouth/Ember/releases/latest)

[Why Ember](#why-ember) · [Features](#features) · [Supported agents](#supported-agents) · [Installation](#installation) · [Privacy](#privacy) · [Model prices](#model-prices) · [Development](#development)

</div>

---

## Why Ember

Your coding agents already leave detailed logs on your disk. Ember reads them and answers three questions, with no account, no server and no setup:

| | Question | Ember's answer |
| :---: | --- | --- |
| 🔋 | **How much do I have left?** | Your subscription quota (5-hour and weekly windows), with the time of the next reset. |
| 💸 | **What would it have cost me?** | Spend in API equivalent, per day, per model and per project. |
| 📈 | **Am I keeping pace?** | Your usage compared with the ideal pace, and a projection up to the reset. |

## Features

### First launch

The first time you open it, a five-screen welcome shows the AIs it found and what they spent over 30 days, then lets you choose what the menu bar shows, the alerts and a budget. Notifications are only asked for when you click “Allow”. To see it again: *Settings › About*.

### Menu bar

A discreet flame, **green** while all is well, **orange** from 80% of the quota, **red** from 95%. Next to it, the number you care about: quota left or today's spend, with an optional mini gauge. The quota shown is the window closest to its limit (“5 h · 12%”), which also sets the color and the gauge. If the reading is old, a “?” follows the percentage, and the colored flame or the gauge is faded.

A click opens the popover:

- the AI closest to its limit in large, with the percentage left and a bar for each window (5-hour, weekly…); the others take one row each. At most three AIs are visible, “…” opens the dashboard for the rest;
- the sessions in progress, from Claude, Codex, Gemini and Mistral: one detailed card (project, active time without breaks of 10 min or more, cost and model), or one row each when several run at once;
- today's spend compared with a usual day (the median of your days with spend), in orange when the day is unusual, the last 30 days', and the most active sources;
- a mini chart of the last 7 days, today included, with a dashed line for a usual day. Hover over a day to see its spend.

Choose what the popover shows in *Settings › Menu bar › Menu content*.

<kbd>⌘R</kbd> refresh · <kbd>⌘D</kbd> dashboard · <kbd>⌘,</kbd> settings · <kbd>⌘Q</kbd> quit

A **global keyboard shortcut**, off at first, can also open this popover from any app. Pick it in *Settings › General*.

Ember also has a **Dock icon**: click it to open the dashboard. A right click gives your latest conversations, refresh, pausing the alerts and the settings. The icon carries the quota left, or today's spend, or nothing. Choose in *Settings › General*, where you can also hide it.

### Dashboard

- **Overview:** spend, tokens, pace and month projection, with a likely range. Models without a price or with an approximate price are flagged under the totals.
- **Quota curves:** actual usage against the ideal pace, ahead and behind zones, projection at the current pace and a tooltip on hover.
- **Collapsible sections:** click a title to fold or unfold sessions, rankings and the Analysis cards. Ember remembers your choice.
- **Tooltips:** on the spend charts, the details follow the pointer (they stay at the top of the chart when macOS reduces motion).
- **Rankings:** models and projects sorted by cost, with a proportional bar and share of the total. Projects with the same name are told apart by their parent folder. Click a row to see only that model or project on every page.
- **Periods:** today, 7 or 30 days, everything, or two dates of your choice. Ember brings back the page, the period, the filters and the order of the sessions when it reopens, but not a day picked in the calendar nor a search.
- **Comparison:** spend and tokens are compared with the same length of time just before, with the same filters (except for “All”). If the period includes today, the comparison stops at the same time on the last day. That last hour is estimated. If an agent's history is too short, Ember doesn't compare and names that agent on hover.
- **Token breakdown:** input, output, cache read and cache write, each bar as long as its share of the total.
- **One page per agent,** with its own models, projects and tokens.
- **Sessions:** on the Claude, Codex, Gemini and Mistral pages, the history of that agent's sessions with the conversation title (Claude Code, Codex and Mistral Vibe, when there is one), the project, date, active time, tokens, cost and last model used. Sort them by date, cost, active time or tokens, and search by title, project or model. For Claude Code, a button copies the command that reopens the conversation in its folder, as long as its log and folder still exist. In discreet mode, titles are hidden. The period and project filters apply. Cost and tokens always cover the whole session. The export button saves every session found to CSV, in the order shown: id, start, last message (local time), project, model, messages, tokens, active minutes and cost. Titles and project paths aren't included. For Codex, “messages” counts requests, and a session read only from its local database has only an estimated total, without active time. Kiro and Cursor have no session list: they only keep an estimated total per conversation.
- **Pinned conversations:** the star keeps a conversation at the top of the history.
- **Price of a conversation:** the price of each message as a curve, with Claude Code's automatic summaries marked and what a message cost just before and just after, plus the share of its sub-agents.
- **Cost by tool (estimate):** what terminal commands, file reading, connectors… weigh in the price of Claude Code conversations. The logs give no price by tool: Ember works it out from the size of the exchanges.
- **Search everywhere:** <kbd>⌘K</kbd> finds a conversation of any AI, a project, a page or a setting. Arrows choose, <kbd>Return</kbd> opens, <kbd>Esc</kbd> closes.
- **Keyboard:** <kbd>⌘1</kbd> to <kbd>⌘9</kbd> switch pages, in the order of the sidebar.

The spend chart comes in **four styles**, to pick in *Settings › General › Dashboard*:

| Style | What it shows |
| --- | --- |
| **Bars and average** | Bars stacked by source or by model, with the average. Per day, week or month. |
| **Month to date** | Cumulative curve, end-of-month projection with its range and comparison with last month. |
| **Calendar** | One square per day, colored by spend, with details on hover. Click a day to show it alone, and again to go back. With the keyboard: Tab, arrows and Return. Each day also has a description for VoiceOver. |
| **Current period** | Thin bars, current period highlighted, without empty days. |

### Live Claude quota

Ember shows the **real percentage** of your Claude subscription. It asks **Claude Code**, which it starts briefly in the background, without tools or MCP servers and without sending any message to Claude. Claude Code uses its own sign-in: **Ember never touches the token or the keychain.**

You need [Claude Code](https://code.claude.com/docs/en/setup) installed (the Terminal version) and signed in with a Claude subscription. Readings are at least 4 minutes apart, and further apart after several failures.

If your subscription also has weekly limits per model (Opus, Sonnet…), each one gets its own “Weekly · Opus” card and alert.

If the reading fails, Ember says so, retries on its own, estimates the 5-hour session from your usage and shows the date of old readings. If Claude Code's sign-in has ended, sign in again with `/login`.

This reading uses an **experimental** Claude Code feature (`get_usage`): a Claude Code update may break it.

### Alerts

- **Monthly budget:** notification at 80% then at 100%. From the 5th of the month, another one warns you if the projection goes over the budget.
- **Per-project budget:** a monthly amount for each project you choose, with the same alerts at 80% and 100%. Each one's spend shows in the overview.
- **Quota:** notification at the threshold of your choice (just one: 30, 20, 10 or 5% left), when the limit is reached, then when the quota is available again. Another one, off at first, warns you if it may run out before it resets. Each can be turned off separately.
- **Unusual day:** when a day costs at least 3 times a usual day (the median of your days with spend) and over $10, often an AI stuck in a loop. Once a day at most, after 7 days of use, and you can turn it off.
- **Weekly summary:** from Monday at 8 am, last week's spend, how it changed and the top project. If your Mac was off, it arrives later in the week. There is none after a week without spend, and you can turn it off.
- **A click** on a notification opens the matching page. Buttons pause the alerts for an hour or, when it is about a conversation, open it.

### Settings

- A window in the spirit of System Settings, with a live preview of the menu bar icon.
- **Data and prices:** for each model used, the price applied, the total cost and where the price comes from.
- **Euros:** show amounts in euros, at a rate you type yourself: Ember asks no website for it. Model prices and CSV exports stay in dollars.
- **CSV export:** pick the period, agent, model, project and where to save the file. From the dashboard, the export uses the filters shown. The file holds project names, never their paths. For Codex, the `messages` column counts usage records.
- **Hiding:** in *Sources*, hide the agents and projects you don't care about. They disappear from the display, the totals, the alerts and the export. Their data is still read and kept: you can show them again at any time.
- **Data folder** one click away.
- **Danger zone:** erases Ember's data, protected by a typed confirmation.

### Built-in updates

Ember updates itself from GitHub Releases. Each archive carries an **Ed25519 signature**, checked before installing.

Before installing, you can read the notes of the offered version in *Settings › About*. In the menu bar, “See what's new” opens that page. Ember shows these notes without loading images or opening their links. Very long notes are cut. If you skipped versions, their notes are on GitHub, under “All versions”. The signature protects the archive, not the notes.

Ember keeps the old version until the new one has run for 10 seconds and finished its first reading (within one minute at most), or until you quit it normally. If the new version doesn't open or stops abruptly before that, the old one is put back and reopened, with a warning, visible offline too. A version still open is never force-quit. This automatic rollback only brings back the old app, not the old data. It depends on the version you update **from**: it doesn't exist in 0.9.1 or earlier.

## Supported agents

| Agent | Spend and tokens | Quota | Source read |
| --- | :---: | :---: | --- |
| **Claude Code** | ✓ | ✓ live | `~/.claude/projects/**/*.jsonl` |
| **Codex** | ✓ | ✓ | `~/.codex/sessions/**/*.jsonl` and `.jsonl.zst` |
| **Gemini CLI** | ✓ | — | `~/.gemini/tmp/*/chats/**/*.jsonl` and, for older versions, `~/.gemini/tmp/*/chats/*.json` |
| **Mistral Vibe** (app and command line) | ✓ | — | `~/.vibe/logs/session/**/meta.json` and `~/.vibe/logs/session/unified/*/journal/*.jsonl` |
| **Kiro CLI** | ✓ | — | Kiro's local SQLite database |
| **Cursor** | ✓ when available | — | `state.vscdb` |

Codex compresses its older sessions: to read them, Ember needs `zstd` (`brew install zstd`). Without it, it estimates their usage from the total Codex saved, when there is one, and says so in Sources.

Ember also spots the other AI tools installed or running on the Mac (Copilot, ChatGPT, Kimi…) and lists them in Sources, even when they leave no readable counter.

## Installation

1. Download **`Ember-x.y.z.dmg`** from the [latest release](https://github.com/AlexMouth/Ember/releases/latest).
2. Open the `.dmg` and drag **Ember** into **Applications**.
3. Launch Ember: the flame appears in the menu bar.

> [!NOTE]
> Ember is ad-hoc signed but not notarized by Apple. On first launch, right-click Ember, then **Open**, and confirm with **Open**. If macOS still blocks the app:
>
> ```bash
> xattr -dr com.apple.quarantine /Applications/Ember.app
> ```

**Requirements:** macOS 14 Sonoma or later, on an Apple Silicon Mac (M1 or later). Intel Macs are no longer supported since 0.16.0. On macOS 26, the interface uses Liquid Glass. Ember speaks English or French, following your Mac's language. To change it for Ember alone: *Settings › General › Language* in Ember.

## Privacy

> [!IMPORTANT]
> **Everything is computed on your Mac.** Ember has no account and no server, collects nothing and sends no usage statistics.

- **Files:** agent logs are opened read-only. The cache (which includes conversation titles), the quota history (35 days), the usage history and the price history stay in `~/Library/Application Support/Ember`. So does `summary.json`, a short summary (spend, last 7 days, quotas) that other apps on your Mac can read; Ember sends it nowhere.
- **Mistral Vibe:** Vibe drops its old journals but keeps each conversation's total. Ember counts the requests it could read on their own date, and puts the rest at the start of the conversation.
- **Deleted logs:** when a Claude Code, Codex, Gemini CLI or Mistral Vibe log disappears, the usage Ember had already read from it is kept, with no time limit and without being counted twice. Only dates, models, projects (folder name and path), tokens, ids and fast-mode use are saved, never the content of conversations. A log deleted before Ember read it can't be recovered. To erase everything, open the *Danger zone* in the settings.
- **Network:** Ember only contacts GitHub, for its updates and its price rules, and models.dev, once a day, to download the public price list. No usage data is sent. The price download can be turned off in *Settings › Data and prices*.
- **Claude Code:** to read the quota, Ember starts Claude Code. It talks to Anthropic and may update its own files and sign-in. This reading can be turned off in *Settings › Claude account*.

## Model prices

Costs are shown in **API equivalent**: what you would have paid as you go for the same tokens. For each model, Ember uses the first price found in this order:

| # | Source | Location |
| :---: | --- | --- |
| 1 | **Your custom prices** | `~/Library/Application Support/Ember/pricing-overrides.json` |
| 2 | **[models.dev](https://models.dev)**, a copy built into the app then refreshed daily | `Sources/Ember/Resources/pricing.json`, then `~/Library/Application Support/Ember/price-history.json` |
| 3 | **Built-in prices** for models missing from models.dev | `Sources/Ember/Resources/pricing-fallbacks.json` |
| 4 | **Same family (≈)**: a new model inherits its family's price (`opus`, `sonnet`, `gpt-5`…) | `Sources/Ember/Resources/pricing-fallbacks.json` |

A model with no known price is counted as **$0** and flagged in the popover, under the dashboard totals and in red in *Settings › Data and prices*.

**Price changes:** Ember keeps the old models.dev prices, and each usage is counted at the price known on its day. A model removed from models.dev keeps its last price. Your custom prices, on the other hand, apply to every day. A few limits:

- a new price applies from the day Ember saw it, which may be after its official date;
- prices from before the first reading aren't known: the oldest known price replaces them;
- a correction made by models.dev is treated as a price change, and a paid price that drops to zero is ignored.

**Long requests, fast mode and surcharges:** some requests cost more than the usual price. Ember applies these rules to each request, before adding up totals: several small requests never count as a long one.

| Model | When | Input and cache | Output |
| --- | --- | :---: | :---: |
| Claude Haiku 5.5 | more than 100,000 tokens sent | × 5 | × 5 |
| Gemini 3.1 Pro Preview (and its `customtools` version) | more than 200,000 tokens sent | × 2 | × 1.5 |
| Gemini 2.5 Pro, until November 30, 2026 | more than 200,000 tokens sent | × 2 | × 1.5 |
| GPT-5.4 and GPT-5.4 Pro (Codex) | more than 272,000 tokens sent | × 2 | × 1.5 |
| Claude Fable 5.2, Mythos 5.2, Opus 5.5 and Opus 5 | fast mode | × 2 | × 2 |
| Codex, all models | fast mode (`priority`) | × 2 | × 2 |
| Claude, all models | US-only processing | × 1.1 | × 1.1 |

Claude also charges $0.01 per web search, on top of tokens. Surcharges add up: a fast Opus 5.5 request processed in the US costs 2 × 1.1 = 2.2 times the usual price.

Tokens sent include the cache, and the whole request moves to the higher price. When Claude answers in several internal steps (`iterations`), each step is judged on its own: only those over the threshold are surcharged. These rules were taken from the Anthropic, OpenAI and Google pages on December 2, 2026. They live in `Sources/Ember/Resources/price-rules.json`, along with the models billed at another one's price. A copy ships with the app, and Ember downloads the version published on GitHub along with the models.dev prices: a new model or a rule change doesn't need an Ember update. The downloaded file is only kept if it is signed with the update key, valid and newer (`updated` field) than the one in use; otherwise Ember keeps its rules. They don't apply to your custom prices, nor to built-in or same-family (≈) prices. A few limits:

- Codex: a request's size is only known if a single request happened since the previous total in the log. Otherwise, the long-request surcharge isn't applied;
- estimated usage keeps the usual price, as does usage from logs deleted before this version of Ember;
- Claude: the Batch discount (−50%) isn't applied, since Claude Code never uses that mode;
- Gemini: tool tokens don't count toward the threshold, since Google's documentation doesn't say. Gemini CLI uses the implicit cache, whose storage is free; only the explicit cache, which Gemini CLI doesn't use, is billed per hour.

**Redirected Gemini models:** since December 1, 2026, the Gemini API redirects Gemini 2.5 Pro to Gemini 3.8 Flash, and Gemini 2.5 Flash to Gemini 3.5 Flash-Lite, and bills them at those models' prices. Ember does the same from that day, by the Mac's calendar, and follows their price changes. Earlier usage keeps its price. The name shown stays the one in the log, and a price you set for a redirected model still wins. Google doesn't say at what time the change happens nor whether it also applies to Vertex AI or every Gemini CLI connection: Ember applies it everywhere.

To fix a price, click **Open…** on that page, edit the file, then click **Reload**: no need to restart Ember. Values are in USD per million tokens, and the model name is case-insensitive:

```json
{
  "my-model": [3.0, 15.0, 0.30, 3.75]
}
```

In order: input, output, cache read, cache write.

The write price is the one for the **5-minute cache**. When Claude Code keeps the cache for **one hour**, Ember multiplies that price by 1.6, which is 2 × the input price at Anthropic's rates. So don't enter the one-hour price yourself.

## Development

**Requirements:** macOS 14 or later, with Xcode or the Command Line Tools (Swift 6).

Build the app:

```bash
./scripts/build_app.sh
```

Run it:

```bash
open build/Ember.app
```

Run the tests:

```bash
./scripts/test.sh
```

`build_app.sh` builds in release (`-Osize`, stripped binary) and ad-hoc signs the app. `test.sh` runs the swift-testing suite: prices (including long requests, fast mode and surcharges), quota projections, reading each agent's logs, cache, CSV export and update checks. The tests check the French texts; `EMBER_LANG=en` shows the app in English. GitHub Actions runs it on every push to `main` and every pull request, then builds the Apple Silicon app and checks it computes the right cost for a made-up log (`.github/workflows/tests.yml`).

<details>
<summary><b>Build variables</b></summary>

<br>

These variables apply to `build_app.sh`, and so to `release.sh` too.

| Variable | Default | Role |
| --- | --- | --- |
| `VERSION` | latest git tag (without `v`) | `CFBundleShortVersionString` |
| `BUILD_NUMBER` | number of commits | `CFBundleVersion` |
| `BUNDLE_ID` | `local.ember.app` | bundle identifier |
| `SIGN_IDENTITY` | `-` (ad-hoc) | signing identity, e.g. `Developer ID Application: …` (turns on the hardened runtime) |
| `ARCHS` | the machine's architecture | e.g. `"arm64"` |

</details>

<details>
<summary><b>Publishing a release</b></summary>

<br>

```bash
VERSION=x.y.z ./scripts/release.sh
```

The script refuses to build if there are uncommitted changes, or if CI (`Tests`) isn't green for the current commit: push first, wait for CI to pass. `SKIP_CI_CHECK=1` skips this check, for example offline.

The script makes four files in `dist/`. **All four must be attached to the GitHub Release:**

| File | Role |
| --- | --- |
| `Ember-<version>.dmg` | manual install |
| `Ember-<version>.zip` | archive for the built-in update |
| `Ember-<version>.zip.sig` | Ed25519 signature of the ZIP, required |
| `Ember-<version>.zip.sha256` | checksum, only used by versions 0.4.2 and earlier |

The built-in update refuses any ZIP whose signature is missing or invalid.

**Signing key:** it never leaves the machine. It lives in `~/.config/ember/update-signing.key`, or wherever `$EMBER_SIGNING_KEY` points. The matching public key is built into `Updater.swift`.

- To create it, once: `swift scripts/sign_update.swift genkey`.
- Back it up: without it, copies already installed can no longer update.

**Price rules:** to change `price-rules.json`, move its `updated` field to the day of the reading, then sign it: `swift scripts/sign_update.swift sign Sources/Ember/Resources/price-rules.json`. Commit the file and its `.sig` together. As soon as they are on `main`, installed copies get them within a day. A test fails if the file changed without being signed again.

**Notarization** (optional): it avoids the macOS warning on first launch. It needs a paid Apple Developer account, a “Developer ID Application” certificate in the keychain, plus `notarytool` and `stapler`.

1. Create a profile once (`notarytool` asks for the app-specific password and keeps it in the keychain):
   ```bash
   xcrun notarytool store-credentials <profile> --apple-id <id> --team-id <team>
   ```
2. Then, for each release:
   ```bash
   SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" NOTARY_PROFILE=<profile> VERSION=x.y.z ./scripts/release.sh
   ```

The script checks the identity before building. It signs and notarizes the app, then the DMG, and stops if Apple rejects either.

</details>

<details>
<summary><b>Debug options</b></summary>

<br>

| Command | Effect |
| --- | --- |
| `Ember --dump` | prints the totals read for each agent |
| `Ember --live` | reads the Claude quota once with Claude Code |
| `Ember --snapshot <folder>` | renders the main screens, the 4 chart styles, the settings, the filters, the export and the sessions as PNG |
| `Ember --open-settings --settings-pane data` | opens a Settings page directly |
| `EMBER_LANG=en` or `fr` | forces the app's language |

The logo is regenerated with `swift scripts/make_icon.swift && ./scripts/make_icns.sh`.

</details>

<details>
<summary><b>Project layout</b></summary>

<br>

| Path | Role |
| --- | --- |
| `Sources/Ember/Providers/` | per-agent readers and automatic discovery |
| `Sources/Ember/Store.swift` | state, refresh, alerts |
| `Sources/Ember/Notifier.swift` | sending notifications and small types used by the Store |
| `Sources/Ember/MenuBarState.swift` | menu bar content |
| `Sources/Ember/Filters.swift` | period and filters of the pages and the export, sorting and searching sessions |
| `Sources/Ember/SessionNotes.swift` | conversation titles and the command to resume one |
| `Sources/Ember/SavedView.swift` | page and period kept on close |
| `Sources/Ember/Compare.swift` | comparison with the previous period |
| `Sources/Ember/Projects.swift` | project names, told apart by their folder |
| `Sources/Ember/ProjectBudgets.swift` | monthly budgets per project |
| `Sources/Ember/WeekReport.swift` | weekly summary |
| `Sources/Ember/UnusualDay.swift` | unusual-day alert |
| `Sources/Ember/Hidden.swift` | hidden agents and projects |
| `Sources/Ember/Export.swift` | CSV export |
| `Sources/Ember/HotKey.swift` | global keyboard shortcut |
| `Sources/Ember/Forecast.swift` | month projection by weekday and range |
| `Sources/Ember/Quota.swift` | quota model and math (pace, projection) |
| `Sources/Ember/LiveClaude.swift` | live Claude quota reading, with Claude Code |
| `Sources/Ember/Design/` | colors, spacing, cards, collapsible sections, chart tooltip |
| `Sources/Ember/QuotaViews.swift` | curves, cards, tooltips |
| `Sources/Ember/SpendChart.swift` | spend chart (4 styles) |
| `Sources/Ember/SpendHeatmap.swift` | spend calendar and each day's details |
| `Sources/Ember/Rankings.swift` | model and project rankings, token breakdown |
| `Sources/Ember/WeekChart.swift` | mini chart of the last 7 days |
| `Sources/Ember/Components.swift` | tiles, sections, sessions and other shared pieces |
| `Sources/Ember/MenuBarView.swift` | menu bar window |
| `Sources/Ember/DashboardView.swift` | dashboard and navigation |
| `Sources/Ember/Screens.swift` | overview and per-agent pages |
| `Sources/Ember/SettingsView.swift` | Settings window and its shared pieces |
| `Sources/Ember/SettingsGeneralPanes.swift` | Settings › General and Menu bar |
| `Sources/Ember/SettingsAlertsPanes.swift` | Settings › Alerts and Claude account |
| `Sources/Ember/SettingsDataPanes.swift` | Settings › Data and prices, Sources, About |
| `Sources/Ember/Pricing.swift` | price resolution (custom, models.dev, built-in, family) |
| `Sources/Ember/SpecialPrice.swift` | prices of long requests, fast mode, surcharges and redirected models |
| `Sources/Ember/PriceRules.swift` | signed price rules: reading, checking and downloading |
| `Sources/Ember/PriceBook.swift` | price history and download from models.dev |
| `Sources/Ember/Updater.swift` | built-in update (Ed25519 signature, rollback) |
| `Sources/Ember/ReleaseNotes.swift` | release notes shown before an update |
| `Sources/Ember/Lang.swift` | the app's language (English or French) |
| `Sources/Ember/Debug.swift` | `--dump`, `--live` and `--snapshot` |
| `Tests/EmberTests/` | swift-testing tests, one file per area (prices, quota, reading, storage, updates…) |

</details>

## Credits

Model prices provided by [models.dev](https://models.dev).

Ember is an independent project, not affiliated with Anthropic, OpenAI, Google, Amazon or Anysphere. Agent names belong to their respective owners.
