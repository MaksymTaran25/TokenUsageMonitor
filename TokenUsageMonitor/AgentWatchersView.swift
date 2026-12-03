// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import SwiftUI

struct AgentWatchersView: View {
    @ObservedObject private var service = AgentWatchersService.shared

    /// Height of all session rows together, measured as they are laid out.
    @State private var rowsHeight: CGFloat = 0
    /// Height of the panel's title bar. The header is exactly as tall, so it shares the
    /// row of the close button and the list starts below the title bar, not under it.
    /// It differs between macOS versions, so the panel passes in what it measures.
    let headerHeight: CGFloat

    /// Tallest the list gets before it starts to scroll: about six sessions.
    private static let maxListHeight: CGFloat = 270

    /// Tallest the whole view gets: header, the rule under it, and a full list.
    static func maxHeight(headerHeight: CGFloat) -> CGFloat { headerHeight + 1 + maxListHeight }

    var body: some View {
        VStack(spacing: 0) {
            panelHeader
            Divider()
            if service.sessions.isEmpty {
                emptyState
            } else {
                sessionList
            }
        }
        .frame(width: 260)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Header

    private var panelHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: "terminal.fill")
                .font(.system(size: 11))
                .foregroundStyle(.green)
            Text("Agent Watchers")
                .font(.system(size: 12, weight: .semibold))
            Spacer()
            if !service.sessions.isEmpty {
                Text("\(service.sessions.count)")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.green))
            }
        }
        .padding(.leading, 30)    // clear of the close button
        .padding(.trailing, 12)
        .frame(height: headerHeight)
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "terminal")
                .font(.system(size: 22))
                .foregroundStyle(.secondary)
            Text("No active Claude sessions")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 30)
    }

    // MARK: - Session list

    private var sessionList: some View {
        ScrollView {
            VStack(spacing: 4) {
                ForEach(service.sessions) { session in
                    SessionRow(session: session)
                }
            }
            .padding(8)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowsHeight = $0 }
        }
        // A scroll view has no height of its own, which left the panel at the size of its
        // empty state with most sessions out of sight. Give it the height of its rows.
        .frame(height: min(max(rowsHeight, 1), Self.maxListHeight))
    }
}

// MARK: - Session row

private struct SessionRow: View {
    let session: AgentSession

    var body: some View {
        // A button, not a tap gesture: this panel floats above other apps and is rarely the
        // key window, and a tap gesture does not respond to a click in a window that is not key.
        Button {
            AgentWatchersService.shared.focus(session: session)
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(Color.green)
                    .frame(width: 7, height: 7)
                    .shadow(color: .green.opacity(0.6), radius: 3)

                VStack(alignment: .leading, spacing: 2) {
                    Text(session.shortName)
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                    Text(session.displayPath)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                Text(verbatim: "PID \(session.id)")   // verbatim: no thousands separator in a process id
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.055))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
