# Changelog

All notable changes to Token Usage Monitor are documented here.

## [1.3.0] - 2026-12-02

### Fixed
- Token and message counts were two to three times too high. Claude Code logs one line per content block of a response and each line repeats the whole response's usage; the parser now counts every response once (keyed on message id + request id) and uses the final count for streamed responses
- The weekly limit for a single model (for example "Weekly · Fable") was missing. The usage endpoint lists it only in a newer `limits` array, which is now read; the bar appears under the weekly one in the popover and in the medium and large widgets
- Agent Watchers: clicking a session did nothing while the panel was not the focused window, which is its normal state. Rows are now buttons and respond to the first click
- Agent Watchers: the panel stayed at the height of its empty state, so with four sessions only two were visible. It now grows with the list (and scrolls past about six), and no longer shows its title twice
- Token counts stay visible when quota data is unavailable (not signed in, offline, rate limited). The problem is shown as a banner above them instead of replacing the whole popover
- Totals of a billion tokens or more read "1.25B" instead of "1249.2M", and model names are shortened for every Claude family ("Fable 5.2"), not only Opus, Sonnet and Haiku
- Updating no longer copies the new version into the old app bundle, which left behind any file the new version had dropped and broke the bundle's code signature. The new app is staged next to the old one and swapped in, and a failed update leaves the installed app untouched
- A "rate limited" answer from the usage API no longer looks like a hang. The app waits for the time the API names and then fetches again on its own; before, it ignored that time, every click on Refresh sent another request and pushed the next automatic try back, up to 30 minutes, and the slower pace stayed after the limit was over. Refresh still updates the token counts meanwhile, and the banner says when the limits will update
- Small widgets say "No quota data - open the app for details" when the app is running but has no quota, instead of telling you to open an app that is already open
- Menu bar icon now appears reliably when the app is launched at login
- The usage request sends a real `User-Agent` (app name, version and repository) instead of a placeholder
- CI reported success even when tests failed; the workflow now fails on a failing test or build

### Changed
- Refined design of the popover. The weekly limits share one card with a row each ("All models", "Fable") instead of a card each; the range switch (24h, 7d, 30d) sits in the token card it changes; that card leads with the total and shows each model's share as a bar, and input, output and cache counts by name, so the parts visibly add up. The popover is shorter and shows more
- Percentages are in the text color and the bar carries the color; from 60% a limit also gets a warning icon and from 85% a critical one, so its state does not depend on color alone. Cards are readable in the light appearance too
- Reset times over a day read "Resets in 1d 23h" instead of "Resets in 47h 34m"; hovering one shows the day and time
- Model colors were chosen so that any two stay apart for red-green color-blind readers and stand out from the background, in both appearances (system purple and indigo, used before for Opus and Fable, were nearly the same)
- Widgets follow the same design, and fit their lists to the size the system gives them instead of running off the edge: models that do not fit are added up in an "others" row
- "Monthly summary" is called "Last 30 days"
- Agent Watchers: the panel's header shares the row of its close button instead of sitting under an empty title bar, and closing the panel with that button switches Watchers off
- Settings: selections are a neutral tint instead of the system accent color, on/off settings are switches, the whole of a footer button responds to a click, not only its icon and label, and the selected color of a custom theme is marked in the light appearance too
- Log parsing reads the transcripts once per refresh instead of twice, memory-maps them, and only decodes lines that carry usage. On a 1.9 GB log directory a refresh went from 26 s and 2.7 GB of memory to about 4 s and 0.5 GB
- Switching between 24 hours, 7 days and 30 days is instant: all three are computed in the same pass, so a switch no longer re-reads the logs or calls the API
- Quota sections are named "Current session" and "Weekly limits", matching Claude's own labels
- Extra usage can be shown as an optional section
- Agent Watchers only lists real Claude Code sessions (started in a terminal or by the Claude desktop app), once per project, instead of every process with "claude" in its command line
- Credentials are read without holding the refresh token in memory; if Claude Code's Keychain entry contains non-ASCII text it is now decoded correctly
- The updater passes paths to its install step as arguments instead of writing a temporary script
- App version is defined once in `project.yml`
- The app leaves the data for the widgets in its own folder, `~/Library/Application Support/TokenUsageMonitor/`, and the sandboxed widget gets read-only access to that folder. Before, the app wrote into the widget's sandbox container. macOS guards a container against apps that are not signed by the same team, so without a team in the signature it stopped the app at launch and asked whether it may "access data from other apps"
- Releases are signed ad hoc and stripped: the signature names no developer, nothing lets a debugger attach, and the binaries no longer contain the path of the folder they were built in. Building from source needs no Apple developer account or team ID (`./build.sh`)

### Added
- Unit tests for the parser, usage-response decoding, credentials decoding, session detection, the updater's install step, rate-limit handling, formatting and layout helpers (134 tests)
- Widgets say "Open the app to sync" when they have no data, and the large widget flags data older than 15 minutes

---

## [1.2.0] - 2026-04-01

### Fixed
- Widgets now appear in the macOS widget picker when installed via Homebrew or DMG
- Replaced App Group shared container with widget's own sandbox container, eliminating the need for a paid Apple Developer account to provision the App Group

---

## [1.1.0] - 2026-04-01

### Fixed
- Fixed pipe deadlock bug that caused Agent Watchers session detection to hang silently
- Fixed incorrect working directory detection in Agent Watchers (missing `-a` flag in `lsof`)
- Agent Watchers polling now only runs while the panel is open

### Changed
- Click any Agent Watcher session to bring its terminal to the foreground (falls back to Finder)
- Launch at login checkbox layout matches Notifications row

---

## [1.0.0] - 2026-03-31

### Added
- Menu bar app showing live rate limit percentage (Five hours / Seven days buckets)
- Small, Medium, and Large desktop widgets via WidgetKit
- Dedicated Weekly Usage small widget for seven-day tracking
- Token breakdown by model (Opus, Sonnet, Haiku) parsed from local Claude logs in `~/.claude/projects/`
- Monthly summary - 30-day cumulative token and message counts
- Customizable menu bar layout - show/hide and drag-to-reorder sections
- Time window switcher - 24h, 7-day, and 30-day views for token stats
- Rate limit handling - graceful fallback on 429, shows last known data
- Auto-refresh every 5 minutes in the background
- OAuth credentials loaded from macOS Keychain (stored by Claude Code CLI)
- App Group data sharing between main app and widget extension
- Custom gauge app icon
- XcodeGen-based project setup (`generate.sh`, `project.yml`)
- Build and DMG packaging script (`build.sh`)
- Source-Available license

### Changed
- Replaced MIT license with Source-Available license

---

[1.3.0]: https://github.com/MaksymTaran25/TokenUsageMonitor/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/MaksymTaran25/TokenUsageMonitor/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/MaksymTaran25/TokenUsageMonitor/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/MaksymTaran25/TokenUsageMonitor/releases/tag/v1.0.0
