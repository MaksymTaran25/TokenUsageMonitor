// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.
//
// The look the popover's parts share: the card, the two text styles next to the
// content, and the small segmented control.

import SwiftUI

// MARK: - Card

private struct Card: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            // A plain tint and not a material: the popover is translucent already, and a
            // second material on top of it all but disappears in the light appearance.
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.055))
            )
    }
}

extension View {
    /// Puts the view on one of the popover's cards.
    func card() -> some View { modifier(Card()) }
}

// MARK: - Text styles

extension Text {
    /// The name of a card or a settings group: says what the content below is.
    func cardTitleStyle() -> some View {
        font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
    }

    /// Supporting detail under or beside a value.
    func detailStyle() -> some View {
        font(.system(size: 10))
            .foregroundStyle(.secondary)
    }
}

// MARK: - Segmented control

/// A row of mutually exclusive options, one of them selected.
///
/// The selection is a neutral tint, so the only color in the popover is the color of
/// the data.
struct SegmentedPicker<Value: Hashable>: View {
    let options: [(label: String, value: Value)]
    let selection: Value
    /// Width of each segment, or nil to share the available width equally.
    var segmentWidth: CGFloat? = nil
    let select: (Value) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                Segment(
                    label: option.label,
                    isSelected: option.value == selection,
                    width: segmentWidth
                ) {
                    select(option.value)
                }
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
    }

    private struct Segment: View {
        let label: String
        let isSelected: Bool
        let width: CGFloat?
        let action: () -> Void

        @State private var isHovered = false

        var body: some View {
            Button(action: action) {
                Text(label)
                    .font(.system(size: 10, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .frame(width: width, height: 18)
                    .frame(maxWidth: width == nil ? .infinity : nil)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(Color.primary.opacity(isSelected ? 0.14 : isHovered ? 0.07 : 0))
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }
}
