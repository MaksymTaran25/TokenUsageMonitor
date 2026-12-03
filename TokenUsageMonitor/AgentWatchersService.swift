// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import Foundation
import AppKit
import SwiftUI
import OSLog

struct AgentSession: Identifiable {
    let id: Int          // PID
    let directory: String

    var shortName: String    { URL(fileURLWithPath: directory).lastPathComponent }
    var displayPath: String  { directory.replacingOccurrences(of: NSHomeDirectory(), with: "~") }
}

@MainActor
final class AgentWatchersService: ObservableObject {
    static let shared = AgentWatchersService()

    @Published private(set) var sessions: [AgentSession] = []

    @Published var isVisible = false {
        didSet {
            if isVisible {
                start()
                showOverlay()
            } else {
                stop()
                sessions = []
                hideOverlay()
            }
        }
    }

    private var timer: Timer?
    private var panel: NSPanel?
    private var closeObserver: NSObjectProtocol?

    // MARK: - Lifecycle

    func start() {
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: - Session detection

    private func poll() {
        Task.detached(priority: .background) {
            let found = Self.detectSessions()
            await MainActor.run { [weak self] in self?.sessions = found }
        }
    }

    private nonisolated static func detectSessions() -> [AgentSession] {
        // -ww: never truncate the command column, whatever ps thinks the terminal width is.
        let output = shell("/bin/ps", ["-ww", "-eo", "pid,ppid,args"])
        guard !output.isEmpty else {
            Logger.data.warning("Agent Watchers - ps returned empty output")
            return []
        }

        let candidates = AgentProcessMatcher.sessions(inPsOutput: output)
        Logger.data.info("Agent Watchers - \(candidates.count) session process(es)")

        var seen = Set<String>()  // deduplicate by directory
        return candidates.compactMap { entry -> AgentSession? in
            let cwd = workingDir(pid: entry.pid)
            Logger.data.info("Agent Watchers PID \(entry.pid) cwd: '\(cwd)'")
            guard !cwd.isEmpty, cwd != "/" else { return nil }
            // Skip duplicate directories (multiple processes for same session)
            guard seen.insert(cwd).inserted else { return nil }
            return AgentSession(id: entry.pid, directory: cwd)
        }
    }

    private nonisolated static func workingDir(pid: Int) -> String {
        let cwd = lsofCwd(pid: pid)
        if !cwd.isEmpty && cwd != "/" { return cwd }

        // claude changes its cwd to / at startup - fall back to parent process cwd
        let ppidOut = shell("/bin/ps", ["-p", "\(pid)", "-o", "ppid="])
        if let ppid = Int(ppidOut.trimmingCharacters(in: .whitespacesAndNewlines)), ppid > 1 {
            let parentCwd = lsofCwd(pid: ppid)
            if !parentCwd.isEmpty && parentCwd != "/" { return parentCwd }
        }
        return ""
    }

    private nonisolated static func lsofCwd(pid: Int) -> String {
        let out = shell("/usr/sbin/lsof", ["-a", "-p", "\(pid)", "-d", "cwd", "-Fn"])
        for line in out.split(separator: "\n") where line.hasPrefix("n") {
            return String(line.dropFirst())
        }
        return ""
    }

    @discardableResult
    private nonisolated static func shell(_ path: String, _ args: [String]) -> String {
        guard FileManager.default.isExecutableFile(atPath: path) else {
            Logger.data.warning("Agent Watchers - executable not found: \(path)")
            return ""
        }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: path)
        task.arguments = args
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError  = Pipe()
        do {
            try task.run()
        } catch {
            Logger.data.warning("Agent Watchers - failed to run \(path): \(error.localizedDescription)")
            return ""
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    // MARK: - Session focus

    func focus(session: AgentSession) {
        Task.detached(priority: .userInitiated) {
            // Walk up PPID chain to find the terminal or GUI app that owns this session
            var pid = session.id
            var activated = false
            for _ in 0..<6 {
                let ppidStr = Self.shell("/bin/ps", ["-p", "\(pid)", "-o", "ppid="])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard let ppid = Int(ppidStr), ppid > 1 else { break }
                let found: Bool = await MainActor.run {
                    guard let app = NSRunningApplication(processIdentifier: pid_t(ppid)),
                          let bundle = app.bundleIdentifier,
                          app.activationPolicy == .regular,
                          !bundle.contains("tokenusagemonitor") else { return false }
                    app.activate()
                    if let bundleURL = app.bundleURL {
                        NSWorkspace.shared.openApplication(
                            at: bundleURL,
                            configuration: NSWorkspace.OpenConfiguration()
                        ) { _, _ in }
                    }
                    return true
                }
                if found { activated = true; break }
                pid = ppid
            }
            if !activated {
                _ = await MainActor.run {
                    NSWorkspace.shared.open(URL(fileURLWithPath: session.directory))
                }
            }
        }
    }

    // MARK: - Floating overlay

    private func showOverlay() {
        if let panel { panel.orderFront(nil); return }

        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 260, height: 300),
            styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.title = "Agent Watchers"
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.titlebarAppearsTransparent = true
        p.titleVisibility = .hidden   // the view draws its own header; the title is kept for Mission Control
        // A panel cannot be minimised or zoomed. Without those two the close button shares
        // its row with the header the view draws, instead of sitting in a strip of its own.
        p.standardWindowButton(.miniaturizeButton)?.isHidden = true
        p.standardWindowButton(.zoomButton)?.isHidden = true
        p.isMovableByWindowBackground = true
        // The view is laid out from the panel's top edge, so its header takes the row of the
        // close button, and the controller keeps the panel exactly as large as the view.
        let titleBarHeight = max(28, p.frame.height - p.contentLayoutRect.height)
        let content = NSHostingController(rootView: AgentWatchersView(headerHeight: titleBarHeight))
        content.sizingOptions = [.preferredContentSize]
        content.safeAreaRegions = []
        p.contentViewController = content

        // Closing the panel with its own button switches Watchers off, like the button in
        // the popover does; otherwise that button would still read as on.
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: p, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.panelDidClose() }
        }

        // Bottom right, out of the way. The panel is pinned by its top edge, which is where
        // it stays as sessions come and go, so it is placed with room below for a full list.
        if let screen = NSScreen.main {
            p.setFrameTopLeftPoint(NSPoint(
                x: screen.visibleFrame.maxX - 280,
                y: screen.visibleFrame.minY + 20 + AgentWatchersView.maxHeight(headerHeight: titleBarHeight)
            ))
        }
        p.orderFront(nil)
        panel = p
    }

    private func hideOverlay() {
        forgetPanel()?.close()
    }

    /// The panel was closed with its own close button.
    private func panelDidClose() {
        guard forgetPanel() != nil else { return }   // closed by hideOverlay: nothing left to do
        isVisible = false
    }

    /// Lets go of the panel and of the observer on it, and returns the panel if there was one.
    @discardableResult
    private func forgetPanel() -> NSPanel? {
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
        defer { panel = nil }
        return panel
    }
}
