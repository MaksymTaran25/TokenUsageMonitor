// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import SwiftUI
import AppKit

/// Ensures the menu bar icon appears reliably on launch-at-login.
/// NSApplicationDelegate fires early enough to set the activation policy
/// before SwiftUI's MenuBarExtra tries to install the status item.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // .accessory = no Dock icon, menu bar only.
        // Setting this explicitly avoids a race where macOS may not
        // register the status item on auto-launch at login.
        NSApplication.shared.setActivationPolicy(.accessory)
    }
}

@main
struct TokenUsageMonitorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var dataManager = DataManager()
    @StateObject private var theme       = ThemeManager.shared

    init() {
        NotificationService.shared.setup()
        Task { await UpdateService.shared.checkForUpdates() }
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environmentObject(dataManager)
        } label: {
            HStack(spacing: 4) {
                Image(nsImage: {
                    let img = NSImage(named: "AppIcon") ?? NSImage()
                    img.size = NSSize(width: 18, height: 18)
                    return img
                }())
                Text(dataManager.titleLabel)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(menuBarStatusColor)
            }
        }
        .menuBarExtraStyle(.window)
    }

    private var menuBarStatusColor: Color {
        guard let status = dataManager.snapshot.primaryBucket?.status else { return .primary }
        switch status {
        case .normal:   return theme.normalGlow
        case .warning:  return theme.warningGlow
        case .critical: return theme.criticalGlow
        }
    }
}
