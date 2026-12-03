<p align="center">
  <img src="TokenUsageMonitor/Assets.xcassets/AppIcon.appiconset/icon_256x256.png" width="128" />
</p>

<h1 align="center">Token Usage Monitor</h1>

<p align="center">
  Monitor your Claude AI usage limits directly from your macOS menu bar and desktop widgets.
</p>

<p align="center">
  <a href="https://github.com/MaksymTaran25/TokenUsageMonitor/actions/workflows/ci.yml"><img src="https://github.com/MaksymTaran25/TokenUsageMonitor/actions/workflows/ci.yml/badge.svg" alt="CI" /></a>
  <a href="https://github.com/MaksymTaran25/TokenUsageMonitor/releases/latest"><img src="https://img.shields.io/github/v/release/MaksymTaran25/TokenUsageMonitor?label=release&logo=github" /></a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B-blue?logo=apple" />
  <img src="https://img.shields.io/badge/Swift-5.9-orange?logo=swift" />
  <img src="https://img.shields.io/badge/SwiftUI-WidgetKit-green?logo=swift" />
  <img src="https://img.shields.io/badge/Xcode-16%2B-blue?logo=xcode" />
  <img src="https://img.shields.io/badge/Claude-Pro%20%7C%20Max%20%7C%20Team-d4a574?logo=anthropic" />
<a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" /></a>
</p>

> **Disclaimer:** This is an unofficial, community-built tool. It is **not affiliated with, endorsed by, or supported by Anthropic**. It uses undocumented APIs that may change or break at any time. Use at your own risk.

---

## Screenshots

### Menu Bar Popover

<p align="center">
  <img src="screenshots/menubar.png" width="320" alt="Menu Bar Popover" />
</p>

### Widgets

<p align="center">
  <img src="screenshots/large.png" width="360" alt="Large Widget" />
</p>

<p align="center">
  <img src="screenshots/medium.png" width="420" alt="Medium Widget" />
</p>

<p align="center">
  <img src="screenshots/small-current.png" width="190" alt="Small Widget - Current Usage" />
  &nbsp;&nbsp;&nbsp;
  <img src="screenshots/small-weekly.png" width="190" alt="Small Widget - Weekly Usage" />
</p>

---

## Features

- **Menu bar app** - live percentage display of your current rate limit usage
- **Every limit Claude reports** - current session, weekly, and the weekly limit for a single model (for example Fable) when your plan has one, each with the time left until it resets
- **Three widget sizes** - small, medium, and large desktop widgets via WidgetKit
- **Weekly widget** - dedicated small widget for seven-day usage tracking
- **Token breakdown** - total, share of each model, and input, output and cache counts, parsed from local Claude logs; works without signing in
- **Last 30 days** - cumulative token and message counts
- **Customizable layout** - show, hide and reorder sections in the menu bar popover
- **Time windows** - switch between 24h, 7-day, and 30-day views for token stats
- **Rate limit handling** - when the API returns 429 the app keeps the last known limits, waits for the time the API names and says when it will fetch again
- **Auto-refresh** - polls usage data every 5 minutes in the background
- **Agent Watchers** - floating panel that detects active Claude Code sessions and shows their project directories; click a session to bring the app it runs in (Terminal, the Claude app, an editor) to the front

## Prerequisites

- **macOS 14.0** (Sonoma) or later
- **Claude Code CLI** installed and signed in:
  ```bash
  npm install -g @anthropic-ai/claude-code
  claude            # then type /login
  ```
  Signing in is only needed for the quota bars. Token counts come from local logs and work without it.
- A **Claude Pro, Max, or Team** subscription (free plans do not expose usage data)

## Install

### Option 1 - Homebrew

```bash
brew tap MaksymTaran25/tap
brew update
brew install --cask token-usage-monitor
```

### Option 2 - Download DMG

Download the latest `.dmg` from [Releases](https://github.com/MaksymTaran25/TokenUsageMonitor/releases), open it, and drag the app to Applications.

### Option 3 - Build from source

Requirements: Xcode 16+, [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

```bash
git clone https://github.com/MaksymTaran25/TokenUsageMonitor.git
cd TokenUsageMonitor
./build.sh        # builds dist/TokenUsageMonitor.app
./build.sh dmg    # builds and packages into a DMG
```

No Apple developer account is needed: the app is signed ad hoc, which seals the bundle without naming anyone. To work on it in Xcode instead:

```bash
./generate.sh     # generates project and opens Xcode
# Press Cmd + R to build and run
```

> The app is not notarized, which requires Apple's paid developer program, so macOS blocks a downloaded copy on first launch. Go to **System Settings → Privacy & Security** and click **Open Anyway**.

After launching, add widgets by right-clicking the desktop → **Edit Widgets** → search "Token Usage Monitor".

## How It Works

```
 macOS Keychain ──────────► OAuthManager ──► UsageAPI ──► GET /api/oauth/usage
 (Claude Code's sign-in)                                   quota buckets: session, weekly
                                                                     │
 ~/.claude/projects/**/*.jsonl ──► UsageParser ──────────────────────┤
 (Claude Code transcripts)         de-duplicate, aggregate by model  │
                                                                     ▼
                                                               DataManager
                                                    refresh timer, 429 backoff, state
                                                        │                  │
                                                        ▼                  ▼
                                               menu bar popover     widget-data.json
                                                                           │
                                                                           ▼
                                                                    WidgetKit widgets
```

1. **Credentials** come from the Keychain item Claude Code already maintains, so there is no token to paste in. Access is read-only: the app never refreshes, replaces or deletes them.
2. **Rate limits** come from Anthropic's OAuth usage endpoint (`/api/oauth/usage`), polled every 5 minutes by default. After a 429 the app waits for the time in `Retry-After` (or backs off exponentially when there is none) before it asks again.
3. **Token counts** come from Claude Code's local JSONL transcripts in `~/.claude/projects/`.
4. **Widgets** read a snapshot the app writes to `~/Library/Application Support/TokenUsageMonitor/`. The widget extension is sandboxed and its entitlements give it read-only access to that one folder. That avoids App Groups, which need a paid Apple Developer account, and it keeps the app out of the widget's sandbox container, which macOS guards against apps that are not signed by the same team.

### Counting tokens accurately

Adding up every `usage` object in the transcripts gives a number two to three times too high (3.1x over 30 days on the logs this was measured on, 2.4x over 24 hours). Claude Code writes one line per content block of a response (a text block, each tool call, and so on), every one of those lines repeats the usage of the whole response, and resuming a session copies earlier lines into a new file.

The parser therefore counts each response once, keyed on `message.id` + `requestId`, and keeps the final count when a streamed response was logged with a partial one first. Totals are input + output + cache-write + cache-read tokens.

The transcripts also grow into gigabytes, nearly all of it conversation content. Files are memory-mapped, scanned for lines that mention `"usage"`, and only those lines reach the JSON decoder. One pass produces all three windows (24 hours, 7 days, 30 days), so switching between them is instant and never touches the disk or the network. On a 1.9 GB log directory (Apple M5 Max) a refresh went from 26 s and 2.7 GB of memory to about 4 s and 0.5 GB.

### Privacy

- Reads: the access token from Claude Code's Keychain item (never written to), and the transcripts under `~/.claude/projects/`. Only the token counts are kept; message content is not stored, logged or sent anywhere.
- Sends: that token to Anthropic's own usage endpoint, and nothing to anyone else. The only other requests are the update check and update download, both from this repository on GitHub.
- No analytics, no third-party dependencies.

## Project Structure

```
Shared/                              # Compiled into the app, the widget and the tests
├── UsageData.swift                  # Models and pure helpers
├── SharedUI.swift                   # Model colors and the share-of-models bar
├── Constants.swift
└── AppLogger.swift                  # OSLog categories
TokenUsageMonitor/                   # Menu bar app
├── TokenUsageMonitorApp.swift       # Entry point (MenuBarExtra)
├── DataManager.swift                # Refresh loop, backoff, published state
├── UsageAPI.swift                   # Usage endpoint client and response decoding
├── QuotaRequestGate.swift           # When the usage endpoint may be asked again (rate limits)
├── UsageParser.swift                # Transcript scanner and aggregation
├── OAuthManager.swift               # Credential loading (Keychain, then file fallback)
├── OAuthCredentials.swift           # Decoding Claude Code's credentials document
├── KeychainStore.swift              # Read-only Keychain access through /usr/bin/security
├── MenuBarView.swift                # Popover UI
├── LimitViews.swift                 # Limit cards and their meters
├── PopoverStyle.swift               # Card, text styles and segmented control the popover shares
├── SettingsManager.swift            # Preferences
├── ThemeManager.swift               # Color themes
├── NotificationService.swift        # Threshold notifications
├── LaunchAtLoginService.swift
├── UpdateService.swift              # Update check, download and hand-over
├── UpdateInstaller.swift            # The step that swaps the installed app for the new one
├── AgentProcessMatcher.swift        # Recognises Claude Code sessions in the process table
├── AgentWatchersService.swift       # Polls for sessions, brings their app to the front
└── AgentWatchersView.swift
TokenUsageMonitorWidgetExtension/    # Small, medium, large and weekly widgets
TokenUsageMonitorTests/              # Unit tests (no network, no Keychain)
project.yml                          # XcodeGen project definition
build.sh                             # Release build and DMG packaging
```

## Development

The Xcode project is generated from `project.yml`, so there is no `.xcodeproj` in the repository.

```bash
brew install xcodegen
./generate.sh                        # generate the project and open Xcode
```

Run the tests from the command line (this is what CI runs on every push):

```bash
xcodegen generate && xcodebuild test -scheme TokenUsageMonitor -destination 'platform=macOS' -only-testing:TokenUsageMonitorTests CODE_SIGNING_ALLOWED=NO
```

The suite covers the transcript parser (de-duplication, windows, malformed input), every usage-response shape the endpoint has returned, credentials decoding, session detection against real `ps` output, the updater's install step (run for real against throwaway folders), the waiting rules after a rate limit, and the formatting helpers. It uses temporary directories and fixture data, so it needs no Claude account.

## Troubleshooting

**App is blocked by macOS on first launch**
Go to **System Settings → Privacy & Security** and click **Open Anyway**. The app is signed ad hoc and not notarized (see [Build from source](#option-3---build-from-source)), so macOS cannot name its developer.

**Widgets show "No data"**
Open the main app at least once so it can fetch the data and write the snapshot the widgets read. Then right-click a widget → **Edit Widget** to force a refresh.

**Popover says "Not signed in" / widgets show "No quota data"**
The quota bars come from Anthropic's OAuth endpoint, which requires:
- Claude Code CLI to be installed and signed in (run `claude`, then `/login`)
- A Claude Pro, Max, or Team subscription (free plans do not expose usage data)

Until then the menu bar shows the token total for the selected window instead of a percentage, and the token breakdown keeps working.

**Token breakdown shows 0 or no activity**
Make sure `~/.claude/projects/` exists and contains JSONL conversation logs. These are written by Claude Code as you use it.

**Widgets show an old design or old numbers after an update**
macOS can keep running the widget of another copy of the app, for example one left in a build folder (`dist/`, Xcode's DerivedData) or in the Trash. Keep one copy, in Applications, delete the others and empty the Trash, then open the app again.

**Widgets stop updating**
macOS may suspend widget timelines to save power. Open the main app to trigger a manual refresh, which also calls `WidgetCenter.shared.reloadAllTimelines()`.

**Token totals dropped after updating**
Versions up to 1.2.0 counted each response several times (see [Counting tokens accurately](#counting-tokens-accurately)). The lower number is the correct one.

---

## License

[MIT](LICENSE) - free to use, modify, and distribute.
