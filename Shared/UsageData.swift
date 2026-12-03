// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.
//
// Shared between the main app target and the widget extension.
// Keep this file free of any imports beyond Foundation.

import Foundation

// MARK: - Shared snapshot path

let snapshotFileName   = "widget-data.json"
let widgetBundleID     = "com.tokenusagemonitor.app.widget"

/// The folder that holds the snapshot, relative to the user's home folder.
/// The widget's entitlements (in `project.yml`) name the same folder: keep the two in step.
let snapshotFolder     = "Library/Application Support/TokenUsageMonitor"

/// Where the app leaves the snapshot and the widgets read it.
///
/// The file is in the app's own Application Support folder. The widget extension is
/// sandboxed, and its entitlements give it read-only access to that one folder.
///
/// The app used to write into the widget's sandbox container instead. macOS guards a
/// container against every app that is not signed by the same team ("would like to access
/// data from other apps"), and this project is signed without a team, so that stopped
/// working. App Groups are no way out either: they need a team as well.
func sharedSnapshotURL() -> URL? {
    realHomeDirectory()?
        .appendingPathComponent(snapshotFolder, isDirectory: true)
        .appendingPathComponent(snapshotFileName)
}

/// The user's home folder. Inside the sandbox the usual calls return the container instead.
func realHomeDirectory() -> URL? {
    guard let entry = getpwuid(getuid()), let dir = entry.pointee.pw_dir else { return nil }
    return URL(fileURLWithFileSystemRepresentation: dir, isDirectory: true, relativeTo: nil)
}

// MARK: - Quota bucket (from OAuth API)

struct QuotaBucket: Codable, Identifiable {
    /// Name prefix of a weekly limit that covers one model only: "seven_day_fable".
    static let scopedWeeklyPrefix = "seven_day_"

    var id: String { name }
    var name: String          // "five_hour", "seven_day", "seven_day_fable", ...
    var utilization: Double   // 0-100
    var resetsAt: Date?

    /// True for a weekly limit on a single model, as opposed to the one on all models.
    var isScopedWeekly: Bool { name.hasPrefix(Self.scopedWeeklyPrefix) }

    var displayName: String {
        switch name {
        case "five_hour":   return "Current session"
        case "seven_day":   return "Weekly limits"
        case "extra_usage": return "Extra usage"
        default:
            guard isScopedWeekly else { return Self.sentenceCase(name) }
            return "Weekly · " + Self.sentenceCase(String(name.dropFirst(Self.scopedWeeklyPrefix.count)))
        }
    }

    /// What the limit covers, for a row inside the weekly group: "All models", "Fable".
    var scopeName: String {
        if name == "seven_day" { return "All models" }
        guard isScopedWeekly else { return displayName }
        return Self.sentenceCase(String(name.dropFirst(Self.scopedWeeklyPrefix.count)))
    }

    /// "custom_limit" becomes "Custom limit".
    private static func sentenceCase(_ name: String) -> String {
        let spaced = name.replacingOccurrences(of: "_", with: " ")
        return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }

    var status: UsageStatus {
        if utilization >= 85 { return .critical }
        if utilization >= 60 { return .warning }
        return .normal
    }

    var resetLabel: String { resetLabel(now: Date()) }

    /// Time left until the limit resets, in the two largest units that matter:
    /// "Resets in 1d 23h", "Resets in 4h 56m", "Resets in 8m". Empty without a reset time.
    func resetLabel(now: Date) -> String {
        guard let resetsAt else { return "" }
        let minutes = Int(resetsAt.timeIntervalSince(now)) / 60
        guard minutes > 0 else { return "Resetting soon" }
        let d = minutes / 1440, h = (minutes % 1440) / 60, m = minutes % 60
        if d > 0 { return "Resets in \(d)d \(h)h" }
        if h > 0 { return "Resets in \(h)h \(m)m" }
        return "Resets in \(m)m"
    }
}

enum UsageStatus: String, Codable {
    case normal, warning, critical
}

// MARK: - Token counts (from JSONL files)

struct ModelSnapshot: Codable, Identifiable {
    var id: String { model }
    var model: String
    var totalTokens: Int
    var inputTokens: Int
    var outputTokens: Int
    var messageCount: Int

    var formattedTotal: String { formatTokens(totalTokens) }

    /// "claude-opus-4-6" becomes "Opus 4.6". Works for any Claude family, in both the
    /// current naming (family, then version) and the older one ("claude-3-5-sonnet-20241022").
    /// Anything that is not a Claude model id is returned unchanged.
    var shortName: String {
        let lower = model.lowercased()
        guard let prefix = lower.range(of: "claude-") else { return model }
        let parts = lower[prefix.upperBound...].split(separator: "-")

        guard let family = parts.first(where: { $0.allSatisfy(\.isLetter) }) else { return model }
        // Version numbers are one or two digits; the eight-digit release date is not one.
        let version = parts.filter { $0.count <= 2 && $0.allSatisfy(\.isNumber) }.prefix(2)

        let name = String(family).capitalized
        return version.isEmpty ? name : "\(name) \(version.joined(separator: "."))"
    }
}

/// The models to list when there is room for `rows` rows only.
///
/// All of them when they fit. Otherwise the largest ones, with the rest added up in a
/// last row named after how many it stands for ("3 others"), so the rows still account
/// for every token. With a single row there is no room for that, and it is the largest model.
func topModels(_ models: [ModelSnapshot], rows: Int) -> [ModelSnapshot] {
    guard models.count > rows, rows > 0 else { return rows > 0 ? models : [] }
    guard rows > 1 else { return Array(models.prefix(1)) }

    let rest = models.dropFirst(rows - 1)
    let others = ModelSnapshot(
        model:        "\(rest.count) others",
        totalTokens:  rest.reduce(0) { $0 + $1.totalTokens },
        inputTokens:  rest.reduce(0) { $0 + $1.inputTokens },
        outputTokens: rest.reduce(0) { $0 + $1.outputTokens },
        messageCount: rest.reduce(0) { $0 + $1.messageCount }
    )
    return models.prefix(rows - 1) + [others]
}

// MARK: - Combined snapshot

struct UsageSnapshot: Codable {
    var buckets: [QuotaBucket]        // from OAuth API
    var totalTokens: Int              // from JSONL
    var inputTokens: Int
    var outputTokens: Int
    var messageCount: Int
    var byModel: [ModelSnapshot]
    var windowHours: Int
    var lastUpdated: Date
    var monthlyTokens: Int            // always 30-day total from JSONL
    var monthlyMessages: Int

    var primaryBucket: QuotaBucket? { buckets.first { $0.name == "five_hour" } ?? buckets.first }
    var formattedTotal: String      { formatTokens(totalTokens) }

    /// Tokens written to or read from the prompt cache: the part of the total that is
    /// neither input nor output, and on most days by far the largest part.
    var cacheTokens: Int { max(0, totalTokens - inputTokens - outputTokens) }

    static let placeholder = UsageSnapshot(
        buckets: [],
        totalTokens: 0, inputTokens: 0, outputTokens: 0,
        messageCount: 0, byModel: [], windowHours: 24,
        lastUpdated: .distantPast,
        monthlyTokens: 0, monthlyMessages: 0
    )
}

// MARK: - Bucket ordering

/// Canonical display order for quota buckets: shortest window first, the weekly limits
/// together, anything unknown last. Buckets of equal rank go by name, so the order
/// stays the same from one refresh to the next.
func sortedBuckets(_ buckets: [QuotaBucket]) -> [QuotaBucket] {
    func rank(_ bucket: QuotaBucket) -> Int {
        switch bucket.name {
        case "five_hour":   return 0
        case "seven_day":   return 1
        case "extra_usage": return 3
        default:            return bucket.isScopedWeekly ? 2 : 4
        }
    }
    return buckets.sorted { (rank($0), $0.name) < (rank($1), $1.name) }
}

// MARK: - Helpers

/// Parses an ISO 8601 date string, supporting both fractional and whole seconds.
func parseISO8601(_ string: String) -> Date? {
    let fmt = ISO8601DateFormatter()
    fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let d = fmt.date(from: string) { return d }
    fmt.formatOptions = [.withInternetDateTime]
    return fmt.date(from: string)
}

/// Compares dotted version strings numerically, so "1.10.0" is newer than "1.9.3".
/// Missing components count as zero ("1.2" equals "1.2.0").
func isVersion(_ candidate: String, newerThan current: String) -> Bool {
    func components(_ version: String) -> [Int] {
        version.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
    }
    let a = components(candidate), b = components(current)
    for i in 0..<max(a.count, b.count) {
        let ai = i < a.count ? a[i] : 0
        let bi = i < b.count ? b[i] : 0
        if ai != bi { return ai > bi }
    }
    return false
}

/// The window token counts cover, as a label: "24h", "7d", "30d".
func windowLabel(_ hours: Int) -> String {
    switch hours {
    case 24:  return "24h"
    case 168: return "7d"
    default:  return "30d"
    }
}

/// The same window in words, to finish a sentence: "24 hours", "7 days", "30 days".
func windowPhrase(_ hours: Int) -> String {
    switch hours {
    case 24:  return "24 hours"
    case 168: return "7 days"
    default:  return "30 days"
    }
}

/// A message count with its noun: "1 message", "4,338 messages".
func formatMessages(_ n: Int) -> String {
    "\(n.formatted()) \(n == 1 ? "message" : "messages")"
}

/// Compact token count: 999, 16k, 1.5M, 1.25B.
/// Each threshold sits where the smaller unit would round up to 1000 of itself, so the
/// result is never "1000k" or "1000.0M".
func formatTokens(_ n: Int) -> String {
    let value = Double(n)
    if value >= 999_950_000 { return String(format: "%.2fB", value / 1_000_000_000) }
    if value >= 999_500     { return String(format: "%.1fM", value / 1_000_000) }
    if value >= 1_000       { return String(format: "%.0fk", value / 1_000) }
    return "\(n)"
}
