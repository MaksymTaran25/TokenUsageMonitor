// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.
//
// Shared SwiftUI helpers used by both the main app and the widget extension.

import SwiftUI

// MARK: - Model colors

/// The color a model family is drawn in. A family keeps its color wherever it appears.
///
/// The five hues were picked so that every pair of them stays apart for readers with
/// red-green color blindness as well as without, in both appearances, and stands out
/// from the card behind it: OKLab distance of at least 8 under simulated protanopia and
/// deuteranopia, at least 15 unsimulated, contrast of at least 3:1. System purple and
/// indigo, used before, were 4 apart: Opus and Fable looked the same.
func modelSwatchColor(_ name: String, scheme: ColorScheme) -> Color {
    let lower = name.lowercased()
    let dark = scheme == .dark
    if lower.contains("opus")   { return Color(hex: dark ? 0x785EF4 : 0x5631C7) }   // violet
    if lower.contains("sonnet") { return Color(hex: dark ? 0x4E9DFC : 0x378CF1) }   // blue
    if lower.contains("haiku")  { return Color(hex: dark ? 0x11997B : 0x019D7E) }   // aqua
    if lower.contains("fable")  { return Color(hex: dark ? 0xF45D9A : 0xA10157) }   // magenta
    if lower.contains("mythos") { return Color(hex: dark ? 0xC5870A : 0x8C5F02) }   // amber
    return Color(hex: dark ? 0x8E8E93 : 0x7C7C80)
}

extension Color {
    /// An opaque sRGB color from 0xRRGGBB.
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red:   Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8)  & 0xFF) / 255,
            blue:  Double(hex         & 0xFF) / 255
        )
    }
}

/// The dot that stands for a model next to its name.
struct ModelDot: View {
    let name: String
    var size: CGFloat = 8
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Circle()
            .fill(modelSwatchColor(name, scheme: scheme))
            .frame(width: size, height: size)
    }
}

// MARK: - Share of each model

/// One thin bar split by model, widths in proportion to their tokens. The rows listing
/// the models underneath, in the same order, are its legend.
struct ModelShareBar: View {
    let models: [ModelSnapshot]
    var height: CGFloat = 6

    @Environment(\.colorScheme) private var scheme
    private let gap: CGFloat = 2

    private var shown: [ModelSnapshot] { models.filter { $0.totalTokens > 0 } }

    var body: some View {
        GeometryReader { geo in
            let widths = segmentWidths(values: shown.map(\.totalTokens), in: geo.size.width, gap: gap, minimum: 4)
            HStack(spacing: gap) {
                ForEach(Array(zip(shown, widths)), id: \.0.id) { model, width in
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(modelSwatchColor(model.shortName, scheme: scheme))
                        .frame(width: width)
                        .help("\(model.shortName): \(model.formattedTotal) tokens, \(shareLabel(model))")
                }
            }
        }
        .frame(height: height)
        .clipShape(Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Tokens by model")
        .accessibilityValue(shown.map { "\($0.shortName) \(shareLabel($0))" }.joined(separator: ", "))
    }

    private func shareLabel(_ model: ModelSnapshot) -> String {
        formatShare(model.totalTokens, of: shown.reduce(0) { $0 + $1.totalTokens })
    }
}

/// Widths of the parts of a segmented bar `width` wide, with `gap` between neighbours.
///
/// In proportion to `values`, except that a part is never thinner than `minimum`, so a
/// model with a sliver of the tokens is still there to see; the others give up the
/// difference. Values of zero or less get no width.
func segmentWidths(values: [Int], in width: CGFloat, gap: CGFloat, minimum: CGFloat) -> [CGFloat] {
    let parts = values.filter { $0 > 0 }.count
    let room = width - gap * CGFloat(max(parts - 1, 0))
    guard parts > 0, room > 0 else { return values.map { _ in 0 } }
    // Too narrow to give every part the minimum: equal shares are the best there is.
    guard room >= minimum * CGFloat(parts) else { return values.map { $0 > 0 ? room / CGFloat(parts) : 0 } }

    // Parts that fall below the minimum are fixed at it; what is left is shared out again
    // among the rest, which can push another part below the minimum, hence the loop.
    var fixed = Set<Int>()
    while true {
        let free = values.indices.filter { values[$0] > 0 && !fixed.contains($0) }
        let freeRoom = room - minimum * CGFloat(fixed.count)
        let freeTotal = CGFloat(free.reduce(0) { $0 + values[$1] })
        let tooThin = free.filter { freeRoom * CGFloat(values[$0]) / freeTotal < minimum }
        if tooThin.isEmpty {
            return values.indices.map { i in
                if fixed.contains(i) { return minimum }
                return values[i] > 0 ? freeRoom * CGFloat(values[i]) / freeTotal : 0
            }
        }
        fixed.formUnion(tooThin)
    }
}

/// A share as a whole percentage, never rounding something to nothing or almost all to all.
func formatShare(_ part: Int, of total: Int) -> String {
    guard total > 0, part > 0 else { return "0%" }
    let percent = Double(part) / Double(total) * 100
    if percent < 1 { return "<1%" }
    if part < total, percent > 99 { return ">99%" }
    return "\(Int(percent.rounded()))%"
}
