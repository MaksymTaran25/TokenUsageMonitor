# Contributing to Token Usage Monitor

Thanks for your interest in contributing. This is a personal open-source project - contributions are welcome but please read this guide first.

## Before you start

- Check [open issues](https://github.com/MaksymTaran25/TokenUsageMonitor/issues) to avoid duplicate work
- For significant changes, open an issue first to discuss the approach
- This project uses undocumented Anthropic APIs that may change - keep that in mind when adding features that depend on them

## Development setup

**Requirements:**
- macOS 14.0 (Sonoma) or later
- Xcode 16+
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`
- Claude Code CLI installed and signed in: `npm install -g @anthropic-ai/claude-code`, then run `claude` and type `/login`
- A Claude Pro, Max, or Team subscription

**Getting started:**

```bash
git clone https://github.com/MaksymTaran25/TokenUsageMonitor.git
cd TokenUsageMonitor
./generate.sh   # generates TokenUsageMonitor.xcodeproj and opens Xcode
```

Press `Cmd+R` in Xcode to build and run.

> **Note:** The project is signed ad hoc ("Sign to Run Locally"), so it builds and runs without an Apple developer account or a team. Leave it that way in commits: `project.yml` is the source of truth, and a team ID in it would only work on your Mac.

## Project structure

See [Project Structure](README.md#project-structure) in the README. The short version:

- `Shared/` is compiled into the app, the widget extension and the tests. Keep it free of UI and of anything a sandboxed widget cannot do.
- `TokenUsageMonitor/` is the menu bar app. Logic that can be tested without the network or the Keychain lives in its own file (`UsageParser.swift`, `UsageAPI.swift`, `QuotaRequestGate.swift`, `OAuthCredentials.swift`) and is listed under the test target in `project.yml`.
- `TokenUsageMonitorTests/` holds the unit tests.

## Running tests

```bash
xcodebuild test \
  -scheme TokenUsageMonitor \
  -destination 'platform=macOS' \
  -only-testing:TokenUsageMonitorTests \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGNING_ALLOWED=NO
```

Or press `Cmd+U` in Xcode. CI runs the same command on every push and pull request, and fails if a test fails.

## Code style

- Follow existing Swift conventions in the codebase
- Keep files focused - don't add unrelated changes to a PR
- No third-party dependencies - this project intentionally uses only Apple frameworks
- Add unit tests for any new logic in `Shared/` or the parsing layer. Tests must not touch the network, the real Keychain or `~/.claude`
- After adding a file, run `xcodegen generate`; never commit the generated `.xcodeproj`

## Submitting a PR

1. Fork the repo and create a branch from `main`
2. Make your changes with clear, focused commits
3. Run tests and make sure they pass
4. Open a pull request with a clear description of what changed and why

## License

By contributing, you agree that your contributions will be licensed under the same [MIT License](LICENSE) as this project.
