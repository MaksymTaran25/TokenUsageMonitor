// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.
//
// The cards that show usage limits in the popover.

import SwiftUI

// MARK: - One limit

/// A card for a single limit: its name, how much of it is used, and when it resets.
struct LimitCard: View {
    let bucket: QuotaBucket

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(bucket.displayName)
                    .cardTitleStyle()
                Spacer()
                StatusGlyph(status: bucket.status)
                Text(percentLabel(bucket))
                    .font(.system(size: 22, weight: .bold, design: .rounded))
            }

            LimitMeter(bucket: bucket)

            if !bucket.resetLabel.isEmpty {
                ResetCaption(bucket: bucket)
            }
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Several limits of one kind

/// One card for limits that belong together, such as the weekly limit on all models and
/// the weekly limits on single models: a row each, instead of a card each.
struct LimitGroupCard: View {
    let title: String
    let buckets: [QuotaBucket]

    /// The reset time, when every limit in the group has the same one.
    private var sharedReset: QuotaBucket? {
        guard let first = buckets.first, !first.resetLabel.isEmpty,
              buckets.allSatisfy({ $0.resetLabel == first.resetLabel })
        else { return nil }
        return first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .cardTitleStyle()
                Spacer()
                if let sharedReset {
                    ResetCaption(bucket: sharedReset)
                }
            }

            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                ForEach(buckets) { bucket in
                    GridRow {
                        Text(bucket.scopeName)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                        LimitMeter(bucket: bucket)
                        HStack(spacing: 3) {
                            StatusGlyph(status: bucket.status)
                            Text(percentLabel(bucket))
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                        }
                        .gridColumnAlignment(.trailing)
                    }

                    // Outside a row, so it spans the grid: the reset time of this limit only.
                    if sharedReset == nil, !bucket.resetLabel.isEmpty {
                        ResetCaption(bucket: bucket)
                            .padding(.top, -4)
                    }
                }
            }
        }
        .card()
    }
}

// MARK: - Parts

/// The bar of a limit. The fill and the track behind it share the color of the limit's
/// status, so the state reads across the whole bar and not only its filled part.
struct LimitMeter: View {
    let bucket: QuotaBucket
    var height: CGFloat = 6

    @ObservedObject private var theme = ThemeManager.shared
    @Environment(\.colorScheme) private var scheme

    private var fraction: Double { min(max(bucket.utilization / 100, 0), 1) }

    var body: some View {
        let color = theme.color(for: bucket.status)
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(color.opacity(0.16))

                if fraction > 0 {
                    Capsule()
                        .fill(LinearGradient(colors: theme.gradient(for: bucket.status), startPoint: .leading, endPoint: .trailing))
                        // Never thinner than it is tall: a first percent is a dot, not a sliver.
                        .frame(width: max(height, geo.size.width * fraction))
                        // The glow belongs to the dark appearance; on a light card it reads as a smudge.
                        .shadow(color: color.opacity(scheme == .dark ? 0.45 : 0), radius: 5)
                        .animation(.easeInOut(duration: 0.6), value: bucket.utilization)
                }
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)   // the percentage next to it says the same
    }
}

/// Marks a limit that is running out, so its state does not depend on color alone.
struct StatusGlyph: View {
    let status: UsageStatus
    @ObservedObject private var theme = ThemeManager.shared

    var body: some View {
        switch status {
        case .normal:
            EmptyView()
        case .warning:
            glyph("exclamationmark.triangle.fill", label: "Warning")
        case .critical:
            glyph("exclamationmark.octagon.fill", label: "Critical")
        }
    }

    private func glyph(_ name: String, label: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(theme.color(for: status))
            .accessibilityLabel(label)
    }
}

/// "Resets in 4h 56m". Hovering shows the day and time.
struct ResetCaption: View {
    let bucket: QuotaBucket

    var body: some View {
        Text(bucket.resetLabel)
            .detailStyle()
            .help(bucket.resetsAt.map { "Resets \($0.formatted(date: .complete, time: .shortened))" } ?? "")
    }
}

private func percentLabel(_ bucket: QuotaBucket) -> String {
    String(format: "%.0f%%", bucket.utilization)
}
