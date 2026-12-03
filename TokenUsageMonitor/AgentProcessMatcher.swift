// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import Foundation

/// Picks Claude Code sessions out of `ps -eo pid,ppid,args` output.
///
/// A session appears in the process table in one of three shapes:
///
///     claude --resume
///         Started in a terminal. The CLI sets its process title, so no path is left.
///     node /opt/homebrew/bin/claude
///         The same, when the interpreter is still showing.
///     ~/Library/Application Support/Claude/claude-code/<version>/.../Contents/MacOS/claude ...
///         Started by the Claude desktop app, which keeps its own copy of the CLI.
///
/// Looking for the word "claude" anywhere in the line is not enough: that also matches
/// the desktop app, its helper processes, and anything that merely has a folder named
/// Claude among its arguments.
enum AgentProcessMatcher {

    struct Candidate: Equatable {
        let pid: Int
        let ppid: Int
    }

    /// Claude Code sessions in `psOutput`, without the processes one session starts for
    /// itself: those would otherwise show up as extra sessions in the same folder.
    static func sessions(inPsOutput psOutput: String) -> [Candidate] {
        var matched: [Candidate] = []
        for line in psOutput.split(separator: "\n") {
            let fields = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard fields.count == 3,
                  let pid = Int(fields[0]), let ppid = Int(fields[1]),   // the header row fails here
                  isClaudeCodeCommand(fields[2].trimmingCharacters(in: .whitespaces))
            else { continue }
            matched.append(Candidate(pid: pid, ppid: ppid))
        }

        let matchedPIDs = Set(matched.map(\.pid))
        return matched.filter { !matchedPIDs.contains($0.ppid) }
    }

    /// True when `command`, the `args` column of `ps`, is a Claude Code session.
    static func isClaudeCodeCommand(_ command: String) -> Bool {
        let words = command.split(separator: " ")
        guard let executable = words.first else { return false }

        // Started in a terminal: "claude", "/opt/homebrew/bin/claude", "~/.local/bin/claude".
        if isCLI(executable) { return true }

        // The interpreter is still showing: "node /opt/homebrew/bin/claude".
        if ["node", "bun"].contains(lastPathComponent(executable)),
           let script = words.dropFirst().first(where: { !$0.hasPrefix("-") }),
           isCLI(script) || script.hasSuffix("/claude-code/cli.js") {
            return true
        }

        // Started by the desktop app. Its copy of the CLI sits under "Application Support",
        // so the path contains a space and has to be matched as the start of the line
        // instead of as the first word. A dash before the binary's name means the path is
        // an argument to something else: the desktop app's wrapper, which is the session's
        // parent and is not a session itself.
        if command.hasPrefix("/"), let binary = command.range(of: "/Contents/MacOS/claude") {
            let endsThere = command[binary.upperBound...].first.map { $0 == " " } ?? true
            let path = command[..<binary.lowerBound]
            return endsThere && path.contains("/claude-code/") && !path.contains(" -")
        }

        return false
    }

    /// The CLI's executable is named "claude" in lower case; the desktop app's is "Claude".
    private static func isCLI(_ path: Substring) -> Bool {
        lastPathComponent(path) == "claude"
    }

    private static func lastPathComponent(_ path: Substring) -> Substring {
        path.split(separator: "/").last ?? path
    }
}
