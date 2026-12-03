// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import Foundation
import AppKit
import OSLog

struct AppcastEntry: Decodable {
    let version: String
    let url: URL
}

@MainActor
final class UpdateService: ObservableObject {
    static let shared = UpdateService()

    @Published private(set) var availableUpdate: AppcastEntry?
    @Published private(set) var isInstalling = false
    @Published private(set) var installError: String?

    private let feedURL = URL(string: "https://raw.githubusercontent.com/MaksymTaran25/TokenUsageMonitor/main/docs/appcast.json")!

    // MARK: - Check

    func checkForUpdates() async {
        do {
            let (data, _) = try await URLSession.shared.data(from: feedURL)
            let entry = try JSONDecoder().decode(AppcastEntry.self, from: data)
            let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
            if isVersion(entry.version, newerThan: current) {
                availableUpdate = entry
                Logger.api.info("Update available: \(entry.version)")
            } else {
                Logger.api.debug("Already up to date: \(current)")
            }
        } catch {
            Logger.api.debug("Update check failed: \(error)")
        }
    }

    // MARK: - Install

    func downloadAndInstall(_ entry: AppcastEntry) async {
        isInstalling = true
        installError = nil
        defer { isInstalling = false }

        do {
            // 1. Download DMG
            let tmpDMG = FileManager.default.temporaryDirectory
                .appendingPathComponent("TokenUsageMonitor-\(entry.version).dmg")
            try? FileManager.default.removeItem(at: tmpDMG)

            let (downloadedURL, _) = try await URLSession.shared.download(from: entry.url)
            try FileManager.default.moveItem(at: downloadedURL, to: tmpDMG)

            // 2. Mount DMG
            let mountPoint = NSTemporaryDirectory() + "TokenUsageMonitorUpdate"
            try? FileManager.default.removeItem(atPath: mountPoint)
            try FileManager.default.createDirectory(atPath: mountPoint, withIntermediateDirectories: true)

            let mountTask = Process()
            mountTask.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
            mountTask.arguments = ["attach", tmpDMG.path, "-nobrowse", "-readonly", "-mountpoint", mountPoint]
            mountTask.standardOutput = Pipe()
            mountTask.standardError = Pipe()
            try mountTask.run()
            mountTask.waitUntilExit()

            guard mountTask.terminationStatus == 0 else {
                throw UpdateError.mountFailed
            }

            let newAppPath = mountPoint + "/TokenUsageMonitor.app"
            guard FileManager.default.fileExists(atPath: newAppPath) else {
                throw UpdateError.appNotFoundInDMG
            }

            // 3. Launch a background process that waits for us to quit, copies the new app, then relaunches.
            //    Uses Process with explicit arguments to avoid shell injection.
            let currentApp  = Bundle.main.bundleURL.path
            let installDir  = Bundle.main.bundleURL.deletingLastPathComponent().path

            let updateTask = Process()
            updateTask.executableURL = URL(fileURLWithPath: "/bin/bash")
            updateTask.arguments = ["-c", """
                sleep 1.5
                if /bin/cp -Rf "$1" "$2/"; then
                    /usr/bin/hdiutil detach "$3" -quiet 2>/dev/null
                    /usr/bin/open "$4"
                else
                    # Leave the disk image mounted and show it, so the app can be dragged over by hand.
                    /usr/bin/open "$3"
                fi
                """,
                "update",      // $0, the name bash reports the script under
                newAppPath,    // $1
                installDir,    // $2
                mountPoint,    // $3
                currentApp     // $4
            ]
            try updateTask.run()

            Logger.api.info("Update script started - quitting to complete install")
            NSApp.terminate(nil)

        } catch {
            installError = error.localizedDescription
            Logger.api.error("Update install failed: \(error)")
        }
    }

    // MARK: - Errors

    enum UpdateError: LocalizedError {
        case mountFailed
        case appNotFoundInDMG

        var errorDescription: String? {
            switch self {
            case .mountFailed:      return "Failed to mount update package"
            case .appNotFoundInDMG: return "App not found in update package"
            }
        }
    }
}
