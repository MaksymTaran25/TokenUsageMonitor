// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import XCTest

/// The command lines below are what `ps -eo pid,ppid,args` prints on a real machine,
/// with the home folder renamed.
final class AgentProcessMatcherTests: XCTestCase {

    private let desktopSession =
        "/Users/dev/Library/Application Support/Claude/claude-code/2.1.334/0a42002829ef/claude.app/Contents/MacOS/claude --output-format stream-json --verbose"

    private var desktopWrapper: String {
        "/Applications/Claude.app/Contents/Helpers/disclaimer --pgroup -- " + desktopSession
    }

    // MARK: - Sessions

    func testTerminalSession_showsOnlyItsProcessTitle() {
        XCTAssertTrue(AgentProcessMatcher.isClaudeCodeCommand("claude"))
        XCTAssertTrue(AgentProcessMatcher.isClaudeCodeCommand("claude  "), "ps pads the title with spaces")
        XCTAssertTrue(AgentProcessMatcher.isClaudeCodeCommand("claude --resume"))
        XCTAssertTrue(AgentProcessMatcher.isClaudeCodeCommand("claude fix the failing test"))
    }

    func testTerminalSession_startedByFullPath() {
        XCTAssertTrue(AgentProcessMatcher.isClaudeCodeCommand("/opt/homebrew/bin/claude -c"))
        XCTAssertTrue(AgentProcessMatcher.isClaudeCodeCommand("/Users/dev/.local/bin/claude"))
    }

    func testTerminalSession_interpreterStillShowing() {
        XCTAssertTrue(AgentProcessMatcher.isClaudeCodeCommand("node /opt/homebrew/bin/claude --resume"))
        XCTAssertTrue(AgentProcessMatcher.isClaudeCodeCommand(
            "node --no-warnings /opt/homebrew/lib/node_modules/@anthropic-ai/claude-code/cli.js -p hello"))
    }

    func testDesktopAppSession_pathWithSpaces() {
        XCTAssertTrue(AgentProcessMatcher.isClaudeCodeCommand(desktopSession))
    }

    // MARK: - Everything else

    func testDesktopApp_itsHelpersAndItsWrapper_areNotSessions() {
        XCTAssertFalse(AgentProcessMatcher.isClaudeCodeCommand("/Applications/Claude.app/Contents/MacOS/Claude"))
        XCTAssertFalse(AgentProcessMatcher.isClaudeCodeCommand(
            "/Applications/Claude.app/Contents/Frameworks/Claude Helper.app/Contents/MacOS/Claude Helper --type=gpu-process"))
        XCTAssertFalse(AgentProcessMatcher.isClaudeCodeCommand(
            "/Applications/Claude.app/Contents/Frameworks/Claude Helper (Renderer).app/Contents/MacOS/Claude Helper (Renderer) --type=renderer"))
        XCTAssertFalse(AgentProcessMatcher.isClaudeCodeCommand(desktopWrapper))
    }

    func testFolderNamedClaudeInArguments_isNotASession() {
        XCTAssertFalse(AgentProcessMatcher.isClaudeCodeCommand("node /Users/dev/Desktop/Claude/app/server.js"))
        XCTAssertFalse(AgentProcessMatcher.isClaudeCodeCommand("/usr/bin/tail -f /Users/dev/Desktop/Claude/log.txt"))
        XCTAssertFalse(AgentProcessMatcher.isClaudeCodeCommand("/bin/zsh -c claude"))
        XCTAssertFalse(AgentProcessMatcher.isClaudeCodeCommand("grep claude"))
        XCTAssertFalse(AgentProcessMatcher.isClaudeCodeCommand("vim claude"))
    }

    func testThisApp_andEmptyInput_areNotSessions() {
        XCTAssertFalse(AgentProcessMatcher.isClaudeCodeCommand(
            "/Applications/TokenUsageMonitor.app/Contents/MacOS/TokenUsageMonitor"))
        XCTAssertFalse(AgentProcessMatcher.isClaudeCodeCommand(""))
        XCTAssertFalse(AgentProcessMatcher.isClaudeCodeCommand("   "))
    }

    // MARK: - Process table

    func testSessions_parsesAlignedColumnsAndSkipsHeader() {
        let ps = """
          PID  PPID ARGS
            1     0 /sbin/launchd
         2353     1 /Applications/Claude.app/Contents/MacOS/Claude
         4736  2353 \(desktopWrapper)
         4737  4736 \(desktopSession)
          612   540 claude
        """
        XCTAssertEqual(AgentProcessMatcher.sessions(inPsOutput: ps), [
            .init(pid: 4737, ppid: 4736),
            .init(pid: 612, ppid: 540),
        ])
    }

    func testSessions_processStartedByASession_isNotListedSeparately() {
        let ps = """
          612   540 claude
          640   612 claude -p summarize
          641   612 node /Users/dev/tools/mcp-server.js
        """
        XCTAssertEqual(AgentProcessMatcher.sessions(inPsOutput: ps), [.init(pid: 612, ppid: 540)])
    }

    func testSessions_emptyOrUnparseableOutput_returnsNothing() {
        XCTAssertEqual(AgentProcessMatcher.sessions(inPsOutput: ""), [])
        XCTAssertEqual(AgentProcessMatcher.sessions(inPsOutput: "no numbers here\nclaude"), [])
    }
}
