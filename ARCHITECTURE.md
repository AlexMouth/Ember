# How Ember is organized

A short map for whoever changes the code. One folder is one subject, and `Tests/EmberTests/` has the same folders as `Sources/Ember/`.

## The path of a number

1. **`Providers/`** reads the logs of each AI and returns `Entry` values (one request, its tokens, its model).
2. **`Pricing/`** gives each entry its cost.
3. **`Store/`** adds them up by day, project, model and conversation. `Store` is the only shared state: the views read it and never read a log themselves.
4. **`Dashboard/`**, **`MenuBar/`** and the other view folders show it.

A refresh starts from the timer or from `FileWatcher`, when an AI writes to its logs. Only the AIs whose files changed are read again.

## The folders

| Folder | What it holds |
| --- | --- |
| `App/` | start, menus, windows, Dock icon, keyboard shortcut, welcome, debug commands |
| `MenuBar/` | the flame, the text next to it and the small window |
| `Dashboard/` | the main window: sidebar, home page, page of each AI, comparison, goals and badges |
| `Settings/` | one file per page of the Settings window, backup of the settings, room taken by the logs |
| `Search/` | search everywhere (⌘K) |
| `Sessions/` | conversations: cards, history, titles, cost curve |
| `Projects/` | names, groups, budgets, time and weekly follow-up of the projects |
| `Analyses/` | cache savings, cost per message, cost per tool, subscription value |
| `Charts/` | spend chart, calendar, hours, last 7 days |
| `Quota/` | quota readings, projections, curves, budgets per AI, renewal |
| `Alerts/` | when to send a notification, the notifications themselves, their log and their pause |
| `Reports/` | weekly and monthly summaries, PDF, CSV export, `summary.json` |
| `Updates/` | search, check and installation of the updates |
| `Store/` | shared state, refresh, what is kept between two launches |
| `Models/` | plain values used everywhere: usage record, conversation, AI, filter |
| `Providers/` | one file per AI, plus discovery, file cache and folder watching |
| `Pricing/` | prices, price history, rules for long requests and fast mode |
| `Design/` | colors (`Tone.swift`: every color, light and dark), title font, spacing, cards, buttons, gauges, chart tooltip: no view sets its own |
| `Support/` | language, currency, dates, number formats |
| `Resources/` | built-in prices and price rules, the Outfit font (SIL Open Font License) |

## Where to change what

| To… | Start with |
| --- | --- |
| follow a new AI | a new file in `Providers/`, then the list in `Discovery.swift`, its color and icon in `Design/` |
| change a price or a long-request rule | `Resources/*.json` (sign `price-rules.json` again) |
| add a setting | `Store.swift`, its page in `Settings/`, `SettingsBackup.keys`, and `QuickSearch.swift` so that ⌘K finds it |
| add an alert | the rule in `Alerts/`, its sending in `StoreAlerts.swift`, its switch in `AlertsPane.swift` |
| add a card to the home page | `HomeLayout.swift`, `OverviewPage.swift`, and its explanation in `CardHelp.swift` |
| add an item to the Ember menu | `EmberApp.swift` |

## Habits

- Every text shown is written with `tr("français", "English")`.
- The rules (when to alert, what to project) are functions without side effects, so that a test can call them. The views only display.
- Every change of `Store` draws the open window again: publish only what really changed. The refresh spinner and time live in `Store/Activity.swift`; a view that shows them uses `ActivityReader`.
- `Store` is split by subject in `Store/` and `StoreAlerts.swift`; its tests are one suite, `StoreTests`, split the same way.
- Before a change is published: `./scripts/test.sh`, then `./scripts/build_app.sh`. `Ember --snapshot <folder>` draws every page to a file without opening a window.
