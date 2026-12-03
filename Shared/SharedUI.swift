// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.
//
// Shared SwiftUI helpers used by both the main app and the widget extension.

import SwiftUI

/// Maps a model short name to its display color.
func modelSwatchColor(_ name: String) -> Color {
    let lower = name.lowercased()
    if lower.contains("opus")   { return .purple }
    if lower.contains("sonnet") { return .cyan }
    if lower.contains("haiku")  { return .mint }
    if lower.contains("fable")  { return .indigo }
    if lower.contains("mythos") { return .pink }
    return .gray
}
