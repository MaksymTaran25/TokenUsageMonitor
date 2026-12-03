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

/// Returns the URL used by both the main app and widget to share snapshot data.
/// Uses the widget extension's own sandbox container, which:
/// - The widget can always access (it's its own container's Documents directory)
/// - The main app can access because it is not sandboxed (constructs the real path)
/// This avoids the need for App Groups, which require a paid Apple Developer account.
func sharedSnapshotURL() -> URL? {
    let fm = FileManager.default

    // Widget (sandboxed): homeDirectoryForCurrentUser is already the container root,
    // so Documents maps correctly to the widget's own container/Documents.
    if Bundle.main.bundleIdentifier == widgetBundleID {
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first
        else { return nil }
        try? fm.createDirectory(at: docs, withIntermediateDirectories: true)
        return docs.appendingPathComponent(snapshotFileName)
    }

    // Main app (unsandboxed): construct the real path to the widget's container.
    let home = fm.homeDirectoryForCurrentUser
    let url  = home.appendingPathComponent("Library/Containers/\(widgetBundleID)/Data/Documents")
    try? fm.createDirectory(at: url, withIntermediateDirectories: true)
    return url.appendingPathComponent(snapshotFileName)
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

    var resetLabel: String {
        guard let resetsAt else { return "" }
        let seconds = Int(resetsAt.timeIntervalSinceNow)
        guard seconds > 0 else { return "Resetting soon" }
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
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
