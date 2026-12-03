// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import XCTest

/// Runs the real install script against throwaway folders. Only its three side effects
/// are swapped out: the wait for the app to quit, ejecting the disk image and opening
/// things in Finder are replaced by `echo`, so each test can read what would have happened.
final class UpdateInstallerTests: XCTestCase {

    private var root: URL!
    private var newApp: URL { root.appendingPathComponent("mount/TokenUsageMonitor.app") }
    private var installFolder: URL { root.appendingPathComponent("Applications") }
    private var installedApp: URL { installFolder.appendingPathComponent("TokenUsageMonitor.app") }
    private var mountPoint: URL { root.appendingPathComponent("mount") }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("tum-update-\(UUID().uuidString)")
        try write("2.0.0", to: newApp.appendingPathComponent("Contents/version"))
        try write("1.0.0", to: installedApp.appendingPathComponent("Contents/version"))
        // A file the new version no longer ships. It must not survive the update.
        try write("stale", to: installedApp.appendingPathComponent("Contents/removed-in-2.0"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: installFolder.path)
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: - Success

    func testUpdate_replacesTheBundleInsteadOfMergingIntoIt() throws {
        let output = try runInstaller()

        XCTAssertEqual(try installedVersion(), "2.0.0")
        XCTAssertFalse(exists(installedApp.appendingPathComponent("Contents/removed-in-2.0")),
                       "a file missing from the new version was left in the bundle")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: installFolder.path),
                       ["TokenUsageMonitor.app"], "staging folders were left behind")
        XCTAssertEqual(output, ["EJECT detach \(mountPoint.path) -quiet", "OPEN \(installedApp.path)"])
    }

    func testUpdate_clearsLeftoversOfAnInterruptedEarlierUpdate() throws {
        try write("junk", to: installFolder.appendingPathComponent(".TokenUsageMonitor.new/junk"))
        try write("junk", to: installFolder.appendingPathComponent(".TokenUsageMonitor.old/junk"))

        _ = try runInstaller()

        XCTAssertEqual(try installedVersion(), "2.0.0")
        XCTAssertFalse(exists(installedApp.appendingPathComponent("junk")))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: installFolder.path),
                       ["TokenUsageMonitor.app"])
    }

    func testUpdate_installFolderWithSpacesAndShellCharacters() throws {
        let awkward = root.appendingPathComponent("My Apps $(echo x); 'quoted'")
        try FileManager.default.createDirectory(at: awkward, withIntermediateDirectories: true)
        let app = awkward.appendingPathComponent("TokenUsageMonitor.app")
        try FileManager.default.moveItem(at: installedApp, to: app)

        let output = try runInstaller(installedApp: app)

        XCTAssertEqual(try String(contentsOf: app.appendingPathComponent("Contents/version"), encoding: .utf8), "2.0.0")
        XCTAssertEqual(output.last, "OPEN \(app.path)")
    }

    // MARK: - Failure leaves the installed app alone

    func testCopyFails_newAppMissing_keepsInstalledAppAndShowsTheDiskImage() throws {
        try FileManager.default.removeItem(at: newApp)

        let output = try runInstaller()

        XCTAssertEqual(try installedVersion(), "1.0.0")
        XCTAssertEqual(output, ["OPEN \(mountPoint.path)"], "the disk image must stay mounted and be shown")
    }

    func testCopyFails_installFolderNotWritable_keepsInstalledApp() throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: installFolder.path)

        let output = try runInstaller()

        XCTAssertEqual(try installedVersion(), "1.0.0")
        XCTAssertTrue(exists(installedApp.appendingPathComponent("Contents/removed-in-2.0")))
        XCTAssertEqual(output, ["OPEN \(mountPoint.path)"])
    }

    // MARK: - Arguments

    func testBashArguments_pathsAreArgumentsNotScriptText() {
        let args = UpdateInstaller.bashArguments(newApp: "/Volumes/x/New.app", mountPoint: "/Volumes/x",
                                                 installedApp: "/Applications/Token Usage.app")
        XCTAssertEqual(args.first, "-c")
        XCTAssertEqual(args[1], UpdateInstaller.script)
        XCTAssertEqual(Array(args.dropFirst(3)), ["/Volumes/x/New.app", "/Applications", "/Volumes/x", "/Applications/Token Usage.app"])
        XCTAssertFalse(UpdateInstaller.script.contains("/Applications"))
    }

    // MARK: - Helpers

    /// Runs the script and returns the lines its stand-in side effects printed.
    private func runInstaller(installedApp app: URL? = nil) throws -> [String] {
        var args = UpdateInstaller.bashArguments(newApp: newApp.path, mountPoint: mountPoint.path,
                                                 installedApp: (app ?? installedApp).path)
        args[1] = args[1]
            .replacingOccurrences(of: "sleep 1.5", with: "true")
            .replacingOccurrences(of: "/usr/bin/hdiutil", with: "echo EJECT")
            .replacingOccurrences(of: "/usr/bin/open", with: "echo OPEN")
        XCTAssertFalse(args[1].contains("/usr/bin/"), "a side effect is not stubbed")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = args
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
    }

    private func installedVersion() throws -> String {
        try String(contentsOf: installedApp.appendingPathComponent("Contents/version"), encoding: .utf8)
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
}
