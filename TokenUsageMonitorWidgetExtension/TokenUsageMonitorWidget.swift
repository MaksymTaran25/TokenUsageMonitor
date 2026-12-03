// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import WidgetKit
import SwiftUI
import OSLog

private let widgetLogger = Logger(subsystem: "com.tokenusagemonitor.app", category: "Widget")

// MARK: - Timeline provider

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> UsageEntry {
        UsageEntry(date: .now, snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (UsageEntry) -> Void) {
        completion(UsageEntry(date: .now, snapshot: loadSnapshot()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UsageEntry>) -> Void) {
        let entry = UsageEntry(date: .now, snapshot: loadSnapshot())
        // Look again every minute, so a snapshot the app has just written shows up quickly.
        let next  = Calendar.current.date(byAdding: .minute, value: 1, to: .now)!
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    /// The snapshot the main app last wrote.
    ///
    /// The widget cannot work the numbers out itself. It is sandboxed: Claude Code's logs
    /// under ~/.claude and the Keychain item are both out of reach. The app does the
    /// reading and leaves the result in its Application Support folder, the one place
    /// outside the sandbox this extension may read (see `sharedSnapshotURL`).
    private func loadSnapshot() -> UsageSnapshot {
        guard let url = sharedSnapshotURL() else { return .placeholder }
        do {
            let snapshot = try JSONDecoder().decode(UsageSnapshot.self, from: Data(contentsOf: url))
            widgetLogger.debug("Widget refresh: snapshot loaded")
            return snapshot
        } catch {
            // The file is missing until the app has run once. Any other reason is worth a look.
            widgetLogger.debug("Widget refresh: no snapshot (\(error.localizedDescription, privacy: .public))")
            return .placeholder
        }
    }
}

// MARK: - Timeline entry

struct UsageEntry: TimelineEntry {
    var date: Date
    var snapshot: UsageSnapshot
}

// MARK: - Main widget (current usage - small/medium/large)

struct TokenUsageMonitorWidget: Widget {
    let kind = "TokenUsageMonitorWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            ClaudeWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Current Usage")
        .description("Shows your current rate limit usage.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Weekly widget (seven-day usage - small only)

struct WeeklyUsageWidget: Widget {
    let kind = "WeeklyUsageWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            WeeklyWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Weekly Usage")
        .description("Shows your 7-day rate limit usage.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - Widget bundle

@main
struct TokenUsageMonitorWidgetBundle: WidgetBundle {
    var body: some Widget {
        TokenUsageMonitorWidget()
        WeeklyUsageWidget()
    }
}
