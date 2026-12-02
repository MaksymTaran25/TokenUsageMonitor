// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.
//
// Aggregates token usage from Claude Code's local JSONL transcripts.
//
// Two properties of those transcripts shape this parser:
//
// 1. One API response is logged several times. Claude Code writes a line per
//    content block (text, tool call, ...) and each line repeats the response's
//    `usage`; resumed sessions copy earlier lines into a new file. Summing every
//    line over-counts by roughly 3x on real logs, so entries are de-duplicated
//    on `message.id` + `requestId` before anything is added up.
//
// 2. The logs are large (gigabytes after a few months) and almost all of it is
//    conversation content. Files are memory-mapped and scanned line by line, and
//    only lines that mention `"usage"` are handed to the JSON decoder.

import Foundation
import OSLog

private let claudeProjectsDir = FileManager.default
    .homeDirectoryForCurrentUser
    .appendingPathComponent(".claude/projects")

// MARK: - Public entry points

/// Token usage over the last `hours`.
func parseUsage(hours: Int, directory: URL? = nil, now: Date = Date()) -> UsageSnapshot {
    parseUsage(windows: [hours], directory: directory, now: now)[hours] ?? .placeholder
}

/// Token usage for several look-back windows, read from disk in a single pass.
///
/// - Parameters:
///   - windows: Window lengths in hours. Duplicates are ignored.
///   - directory: Root to scan for `.jsonl` files. Defaults to `~/.claude/projects`.
///   - now: The instant the windows end at.
/// - Returns: One snapshot per requested window, keyed by its length in hours.
func parseUsage(windows: [Int], directory: URL? = nil, now: Date = Date()) -> [Int: UsageSnapshot] {
    let started = Date()
    let hoursList = Array(Set(windows))
    guard let widest = hoursList.max() else { return [:] }

    let scan = scanEntries(
        in: directory ?? claudeProjectsDir,
        since: now.addingTimeInterval(-Double(widest) * 3600)
    )

    var result: [Int: UsageSnapshot] = [:]
    for hours in hoursList {
        let cutoff = now.addingTimeInterval(-Double(hours) * 3600)
        // Entries without a timestamp cannot be placed in time; count them rather than drop usage.
        let inWindow = scan.entries.filter { $0.timestamp.map { $0 >= cutoff } ?? true }
        result[hours] = aggregate(entries: inWindow, hours: hours, now: now)
    }

    let elapsedMs = Int(Date().timeIntervalSince(started) * 1000)
    Logger.parser.info("Parsed \(scan.entries.count) message(s) from \(scan.filesRead) file(s) in \(elapsedMs) ms, \(scan.duplicatesDropped) duplicate line(s) dropped")
    return result
}

// MARK: - Scanning

private struct RawEntry {
    var model: String
    var timestamp: Date?
    var inputTokens: Int
    var outputTokens: Int
    var cacheCreationTokens: Int
    var cacheReadTokens: Int

    var totalTokens: Int {
        inputTokens + outputTokens + cacheCreationTokens + cacheReadTokens
    }
}

private struct ScanResult {
    var entries: [RawEntry] = []
    var filesRead = 0
    var duplicatesDropped = 0
}

/// Only lines containing this key can carry token counts.
private let usageMarker = Array("\"usage\"".utf8)

private func scanEntries(in directory: URL, since cutoff: Date) -> ScanResult {
    var result = ScanResult()

    guard let enumerator = FileManager.default.enumerator(
        at: directory,
        includingPropertiesForKeys: [.contentModificationDateKey],
        options: .skipsHiddenFiles
    ) else {
        return result
    }

    // A file last written before the window (plus a buffer) cannot hold entries inside it.
    let oldestRelevantMtime = cutoff.addingTimeInterval(-Constants.Parser.fileModificationBufferSeconds)
    let dates = TimestampParser()

    var unique: [String: RawEntry] = [:]   // de-duplicated on message id + request id
    var unkeyed: [RawEntry] = []           // no message id, so nothing to de-duplicate on

    for case let fileURL as URL in enumerator {
        guard fileURL.pathExtension == "jsonl" else { continue }

        if let mtime = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey])
            .contentModificationDate, mtime < oldestRelevantMtime {
            continue
        }

        guard let data = try? Data(contentsOf: fileURL, options: .mappedIfSafe) else { continue }
        result.filesRead += 1

        forEachLine(in: data, containing: usageMarker) { line in
            guard let (key, entry) = parseEntry(line, dates: dates) else { return }
            if let ts = entry.timestamp, ts < cutoff { return }

            guard let key else {
                unkeyed.append(entry)
                return
            }
            guard let existing = unique[key] else {
                unique[key] = entry
                return
            }
            result.duplicatesDropped += 1
            // While a response streams, later lines carry the larger, final output count.
            if entry.outputTokens > existing.outputTokens {
                var final = entry
                final.timestamp = existing.timestamp ?? entry.timestamp
                unique[key] = final
            }
        }
    }

    result.entries = Array(unique.values) + unkeyed
    return result
}

/// Calls `body` with each newline-delimited line of `data` that contains `marker`.
/// The `Data` passed to `body` aliases `data` and must not outlive the call.
private func forEachLine(in data: Data, containing marker: [UInt8], _ body: (Data) -> Void) {
    data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
        guard let base = buffer.baseAddress else { return }
        let count = buffer.count
        var lineStart = 0

        while lineStart < count {
            let start = base + lineStart
            let lineEnd = memchr(start, 0x0A, count - lineStart).map { base.distance(to: UnsafeRawPointer($0)) } ?? count
            let length = lineEnd - lineStart

            if length >= marker.count, memmem(start, length, marker, marker.count) != nil {
                body(Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: start), count: length, deallocator: .none))
            }
            lineStart = lineEnd + 1
        }
    }
}

/// Decodes one transcript line. Returns `nil` for lines that carry no billable usage.
/// The returned key is `nil` when the line has no message id to de-duplicate on.
private func parseEntry(_ line: Data, dates: TimestampParser) -> (key: String?, entry: RawEntry)? {
    guard let obj     = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
          let message = obj["message"]   as? [String: Any],
          let usage   = message["usage"] as? [String: Any]
    else { return nil }

    let input  = usage["input_tokens"]  as? Int ?? 0
    let output = usage["output_tokens"] as? Int ?? 0
    guard input > 0 || output > 0 else { return nil }

    let entry = RawEntry(
        model:               (message["model"] as? String) ?? (obj["model"] as? String) ?? "unknown",
        timestamp:           (obj["timestamp"] as? String).flatMap(dates.date(from:)),
        inputTokens:         input,
        outputTokens:        output,
        cacheCreationTokens: usage["cache_creation_input_tokens"] as? Int ?? 0,
        cacheReadTokens:     usage["cache_read_input_tokens"]     as? Int ?? 0
    )

    let key = (message["id"] as? String).map { id in
        "\(id)|\((obj["requestId"] as? String) ?? "")"
    }
    return (key, entry)
}

/// ISO 8601 parsing with reused formatters; creating one per line dominates parse time.
private final class TimestampParser {
    private let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let wholeSeconds: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    func date(from string: String) -> Date? {
        fractional.date(from: string) ?? wholeSeconds.date(from: string)
    }
}

// MARK: - Aggregation

private func aggregate(entries: [RawEntry], hours: Int, now: Date) -> UsageSnapshot {
    var modelMap: [String: ModelSnapshot] = [:]
    var totalTokens = 0, inputTokens = 0, outputTokens = 0

    for e in entries {
        var model = modelMap[e.model] ?? ModelSnapshot(
            model: e.model, totalTokens: 0,
            inputTokens: 0, outputTokens: 0, messageCount: 0
        )
        model.inputTokens  += e.inputTokens
        model.outputTokens += e.outputTokens
        model.totalTokens  += e.totalTokens
        model.messageCount += 1
        modelMap[e.model] = model

        totalTokens  += e.totalTokens
        inputTokens  += e.inputTokens
        outputTokens += e.outputTokens
    }

    // Largest first; ties broken by name so the order is stable between refreshes.
    let byModel = modelMap.values.sorted {
        ($0.totalTokens, $1.model) > ($1.totalTokens, $0.model)
    }

    return UsageSnapshot(
        buckets:         [],
        totalTokens:     totalTokens,
        inputTokens:     inputTokens,
        outputTokens:    outputTokens,
        messageCount:    entries.count,
        byModel:         byModel,
        windowHours:     hours,
        lastUpdated:     now,
        monthlyTokens:   0,
        monthlyMessages: 0
    )
}
