// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import SwiftUI
import WidgetKit

// MARK: - Entry view dispatcher

struct ClaudeWidgetEntryView: View {
    var entry: UsageEntry
    @Environment(\.widgetFamily) var family

    var body: some View {
        switch family {
        case .systemMedium: MediumWidgetView(snapshot: entry.snapshot)
        case .systemLarge:  LargeWidgetView(snapshot: entry.snapshot)
        default:            SmallLimitWidgetView(snapshot: entry.snapshot, bucket: entry.snapshot.primaryBucket)
        }
    }
}

struct WeeklyWidgetEntryView: View {
    var entry: UsageEntry

    var body: some View {
        SmallLimitWidgetView(snapshot: entry.snapshot, bucket: entry.snapshot.weeklyBucket)
    }
}

extension UsageSnapshot {
    /// The weekly limit on all models.
    var weeklyBucket: QuotaBucket? {
        buckets.first { $0.name == "seven_day" || $0.name == "weekly" }
    }
}

// MARK: - Small widget - one limit

/// One limit, large: its name, the percentage used, the bar, and when it resets.
struct SmallLimitWidgetView: View {
    var snapshot: UsageSnapshot
    var bucket: QuotaBucket?

    var body: some View {
        if let bucket {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    Text(bucket.displayName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    WidgetStatusGlyph(status: bucket.status)
                }

                Spacer(minLength: 0)

                Text(percentLabel(bucket))
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)

                WidgetProgressBar(value: bucket.utilization / 100, status: bucket.status, height: 6)
                    .padding(.top, 4)

                Text(bucket.resetLabel.isEmpty ? " " : bucket.resetLabel)   // keeps the bar where it is
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            WidgetNoQuotaView(snapshot: snapshot)
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Small widgets without a quota bucket

/// Shown by the small widgets when there is no quota to display.
///
/// Before the app has written its first snapshot, opening it is the fix. After that the
/// app is running but has no quota (not signed in, offline), and its popover says why.
struct WidgetNoQuotaView: View {
    var snapshot: UsageSnapshot

    private var hasSynced: Bool { snapshot.lastUpdated != .distantPast }

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "exclamationmark.circle")
                .font(.system(size: 16))
                .foregroundStyle(.secondary)
            Text(hasSynced ? "No quota data" : "No data")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(hasSynced ? "Open the app for details" : "Open the app to sync")
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }
}

// MARK: - Medium widget - limits on the left, tokens on the right

/// The system decides how large a widget is, and it differs between displays. Where a
/// list may not fit, the layouts below offer it at several lengths, longest first, and
/// `ViewThatFits` takes the longest one there is room for.
struct MediumWidgetView: View {
    var snapshot: UsageSnapshot

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            // Left: limits
            VStack(alignment: .leading, spacing: 6) {
                widgetTitle("Limits")

                if snapshot.buckets.isEmpty {
                    placeholder("No quota data")
                } else {
                    ViewThatFits(in: .vertical) {
                        limitRows(3)
                        limitRows(2)
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            RoundedRectangle(cornerRadius: 1)
                .fill(Color.secondary.opacity(0.15))
                .frame(width: 1)
                .padding(.vertical, 2)
                .padding(.horizontal, 12)

            // Right: tokens
            VStack(alignment: .leading, spacing: 6) {
                widgetTitle("Tokens \u{00B7} \(windowLabel(snapshot.windowHours))")

                if snapshot.byModel.isEmpty {
                    placeholder("No activity")
                } else {
                    ViewThatFits(in: .vertical) {
                        tokens(models: 3)
                        tokens(models: 2)
                        tokens(models: 1)
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
    }

    private func limitRows(_ count: Int) -> some View {
        VStack(spacing: 5) {
            ForEach(snapshot.buckets.prefix(count)) { bucket in
                WidgetBucketRow(bucket: bucket)
            }
        }
    }

    private func tokens(models count: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            TokenTotal(snapshot: snapshot, size: 17)
                .padding(.bottom, 4)

            if snapshot.byModel.count > 1 {
                ModelShareBar(models: snapshot.byModel, height: 5)
                    .padding(.bottom, 6)
            }

            VStack(spacing: 4) {
                ForEach(topModels(snapshot.byModel, rows: count)) { model in
                    WidgetModelRow(model: model, size: 10)
                }
            }
        }
    }

    private func placeholder(_ text: String) -> some View {
        Text(text)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

// MARK: - Large widget - every limit and the full token breakdown

struct LargeWidgetView: View {
    var snapshot: UsageSnapshot

    /// Older than 15 minutes: the app is probably not running.
    private var isStale: Bool {
        snapshot.lastUpdated != .distantPast && snapshot.lastUpdated.timeIntervalSinceNow < -900
    }

    var body: some View {
        // The line of input, output and cache counts goes before the list of models gets short.
        ViewThatFits(in: .vertical) {
            content(models: 5, stats: true)
            content(models: 3, stats: true)
            content(models: 3, stats: false)
            content(models: 2, stats: false)
            content(models: 1, stats: false)
        }
        .padding(16)
    }

    private func content(models count: Int, stats: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Token Usage Monitor")
                .font(.system(size: 12, weight: .semibold))
                .padding(.bottom, 10)

            if isStale {
                HStack(spacing: 4) {
                    Image(systemName: "clock.badge.exclamationmark")
                        .font(.system(size: 9))
                        .foregroundStyle(.orange)
                    Text("Data may be stale - open app to refresh")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
                .padding(.bottom, 8)
            }

            if snapshot.buckets.isEmpty {
                Text("No quota data")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 9) {
                    ForEach(snapshot.buckets) { bucket in
                        LargeWidgetBucketRow(bucket: bucket)
                    }
                }
            }

            RoundedRectangle(cornerRadius: 1)
                .fill(Color.secondary.opacity(0.12))
                .frame(height: 1)
                .padding(.vertical, 11)

            HStack(alignment: .firstTextBaseline) {
                widgetTitle("Tokens \u{00B7} \(windowLabel(snapshot.windowHours))")
                Spacer()
                if !snapshot.byModel.isEmpty {
                    Text(formatMessages(snapshot.messageCount))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.bottom, 6)

            if snapshot.byModel.isEmpty {
                Text("No activity")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else {
                TokenTotal(snapshot: snapshot, size: 18)
                    .padding(.bottom, 7)

                if snapshot.byModel.count > 1 {
                    ModelShareBar(models: snapshot.byModel)
                        .padding(.bottom, 9)
                }

                VStack(spacing: 5) {
                    ForEach(topModels(snapshot.byModel, rows: count)) { model in
                        WidgetModelRow(model: model, size: 11, showsMessages: true)
                    }
                }

                Spacer(minLength: stats ? 8 : 0)

                if stats {
                    HStack(spacing: 14) {
                        tokenStat("Input", snapshot.inputTokens)
                        tokenStat("Output", snapshot.outputTokens)
                        tokenStat("Cache", snapshot.cacheTokens)
                    }
                }
            }
        }
    }
}

// MARK: - Shared widget components

/// The total for the window, as the one large number of its column.
private struct TokenTotal: View {
    let snapshot: UsageSnapshot
    let size: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(snapshot.formattedTotal)
                .font(.system(size: size, weight: .bold, design: .rounded))
            Text("tokens")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }
}

private struct WidgetModelRow: View {
    let model: ModelSnapshot
    let size: CGFloat
    var showsMessages = false

    var body: some View {
        HStack(spacing: 6) {
            ModelDot(name: model.shortName, size: size - 3)
            Text(model.shortName)
                .font(.system(size: size, weight: .medium))
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(model.formattedTotal)
                .font(.system(size: size))
                .monospacedDigit()
            if showsMessages {
                Text("\u{00B7} \(model.messageCount) msg")
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// A limit in the large widget: name and reset time, percentage, bar.
struct LargeWidgetBucketRow: View {
    let bucket: QuotaBucket

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(bucket.displayName)
                    .font(.system(size: 11, weight: .medium))
                if !bucket.resetLabel.isEmpty {
                    Text(bucket.resetLabel)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                WidgetStatusGlyph(status: bucket.status)
                Text(percentLabel(bucket))
                    .font(.system(size: 15, weight: .bold, design: .rounded))
            }
            WidgetProgressBar(value: bucket.utilization / 100, status: bucket.status)
        }
    }
}

/// A limit in the medium widget: name, percentage, bar.
struct WidgetBucketRow: View {
    let bucket: QuotaBucket

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(bucket.displayName)
                    .font(.system(size: 10))
                    .lineLimit(1)
                Spacer(minLength: 4)
                WidgetStatusGlyph(status: bucket.status)
                Text(percentLabel(bucket))
                    .font(.system(size: 12, weight: .bold, design: .rounded))
            }
            WidgetProgressBar(value: bucket.utilization / 100, status: bucket.status)
        }
    }
}

/// The bar of a limit. Fill and track share the color of the limit's status.
struct WidgetProgressBar: View {
    let value: Double
    let status: UsageStatus
    var height: CGFloat = 5

    private var gradient: LinearGradient {
        let colors: [Color]
        switch status {
        case .normal:   colors = [.teal, .cyan]
        case .warning:  colors = [.orange, .yellow]
        case .critical: colors = [.red, .pink]
        }
        return LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(statusColor(status).opacity(0.16))
                if value > 0 {
                    Capsule()
                        .fill(gradient)
                        .frame(width: max(height, geo.size.width * min(value, 1)))
                }
            }
        }
        .frame(height: height)
    }
}

/// Marks a limit that is running out, so its state does not depend on color alone.
struct WidgetStatusGlyph: View {
    let status: UsageStatus

    var body: some View {
        if status != .normal {
            Image(systemName: status == .critical ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(statusColor(status))
                .accessibilityLabel(status == .critical ? "Critical" : "Warning")
        }
    }
}

// MARK: - Shared helpers

private func widgetTitle(_ text: String) -> some View {
    Text(text)
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(.secondary)
        .lineLimit(1)
}

private func tokenStat(_ label: String, _ value: Int) -> some View {
    HStack(spacing: 4) {
        Text(label)
            .foregroundStyle(.secondary)
        Text(formatTokens(value))
            .monospacedDigit()
    }
    .font(.system(size: 10))
}

private func percentLabel(_ bucket: QuotaBucket) -> String {
    String(format: "%.0f%%", bucket.utilization)
}

private func statusColor(_ status: UsageStatus) -> Color {
    switch status {
    case .normal:   return .cyan
    case .warning:  return .orange
    case .critical: return .red
    }
}
