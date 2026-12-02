// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import Foundation

/// Read-only access to one generic-password item in the login Keychain, through
/// `/usr/bin/security`.
///
/// Going through the `security` tool instead of the SecItem API is deliberate. Claude Code
/// creates its credentials item with that tool, which puts the tool on the item's access
/// list, so reading the same way never raises a Keychain prompt. An unsigned or locally
/// built app calling SecItem directly would prompt on every refresh.
struct KeychainStore {
    let service: String

    /// The stored secret, or `nil` when the item does not exist or cannot be read.
    func read() -> String? {
        let result = run(["find-generic-password", "-s", service, "-w"])
        guard result.status == 0 else { return nil }
        let value = Self.decode(securityOutput: result.output)
        return value.isEmpty ? nil : value
    }

    /// Undoes the encoding `security ... -w` applies to its output.
    ///
    /// The tool prints a secret verbatim only when every byte is printable ASCII.
    /// Anything else, such as an accented name inside a JSON document, is printed as
    /// hex, so hex output is decoded when it stands for text the tool would have
    /// encoded. (A secret that is itself a hex string of such text cannot be told
    /// apart; the JSON documents stored here never are.)
    static func decode(securityOutput: String) -> String {
        let value = securityOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count.isMultiple(of: 2),
              value.utf8.allSatisfy({ UInt8(ascii: "0")...UInt8(ascii: "9") ~= $0
                                   || UInt8(ascii: "a")...UInt8(ascii: "f") ~= $0
                                   || UInt8(ascii: "A")...UInt8(ascii: "F") ~= $0 })
        else { return value }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(value.utf8.count / 2)
        var index = value.startIndex
        while index < value.endIndex {
            let next = value.index(index, offsetBy: 2)
            guard let byte = UInt8(value[index..<next], radix: 16) else { return value }
            bytes.append(byte)
            index = next
        }

        let isPrintableASCII = bytes.allSatisfy { (0x20...0x7E).contains($0) }
        guard !isPrintableASCII, let decoded = String(bytes: bytes, encoding: .utf8) else { return value }
        return decoded
    }

    private func run(_ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = arguments
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError  = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return (-1, "")
        }
        // Drain the pipe before waiting so a large secret cannot fill it and stall the tool.
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }
}
