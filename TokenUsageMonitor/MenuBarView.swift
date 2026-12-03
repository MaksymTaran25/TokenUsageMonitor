// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject var dm: DataManager
    @ObservedObject private var settings = SettingsManager.shared
    @ObservedObject private var updater  = UpdateService.shared
    @ObservedObject private var theme    = ThemeManager.shared
    @ObservedObject private var watchers = AgentWatchersService.shared
    @State private var showSettings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.bottom, 12)

            if let update = updater.availableUpdate {
                updateBanner(update)
            }

            if showSettings {
                settingsPanel
            } else if isFirstLoad {
                loadingView
            } else {
                // A quota problem (not signed in, offline, rate limited) is shown above the
                // data instead of replacing it: token counts come from local logs and
                // stay valid without the API.
                if let err = dm.errorMessage {
                    errorView(err)
                        .padding(.bottom, 8)
                } else if dm.isRateLimited {
                    rateLimitedBanner
                }
                // Sections in the order the user gave them. One with nothing to show takes no room.
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(settings.visibleSections, id: \.self) { sectionID in
                        sectionView(for: sectionID)
                    }
                    // The range also decides what the widgets show, so it stays within
                    // reach when the card that normally holds it is hidden.
                    if !settings.isVisible("token_breakdown") {
                        HStack {
                            Text("Token range")
                                .cardTitleStyle()
                            Spacer()
                            rangePicker
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 2)
                    }
                }
            }

            footer
                .padding(.top, 12)
        }
        .padding(16)
        .frame(width: 320)
    }

    /// True until the first refresh after a fresh install finishes: nothing to show yet.
    private var isFirstLoad: Bool {
        dm.isLoading && dm.snapshot.lastUpdated == .distantPast
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            AppIcon(size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text("Token Usage Monitor")
                    .font(.system(size: 13, weight: .semibold))
                if dm.snapshot.lastUpdated > .distantPast {
                    (Text("Updated ") + Text(dm.snapshot.lastUpdated, style: .relative) + Text(" ago"))
                        .detailStyle()
                }
            }
            Spacer()
            if dm.isLoading {
                ProgressView()
                    .scaleEffect(0.5)
                    .frame(width: 16, height: 16)
            }
        }
    }

    // MARK: - Dynamic section dispatcher

    @ViewBuilder
    private func sectionView(for id: String) -> some View {
        switch id {
        case "monthly_card":
            if dm.snapshot.monthlyTokens > 0 {
                monthlyCard
            }
        case "token_breakdown":
            // While the first numbers of a window are still being read there is nothing to say yet.
            if !dm.snapshot.byModel.isEmpty || !dm.isLoading {
                tokenCard
            }
        default:
            // A limit. The weekly section also holds the weekly limits on single models,
            // and shows them as rows of one card.
            let buckets = dm.snapshot.buckets.filter { $0.name == id || (id == "seven_day" && $0.isScopedWeekly) }
            if buckets.count > 1 {
                LimitGroupCard(title: SettingsManager.sectionLabels[id] ?? id, buckets: buckets)
            } else if let bucket = buckets.first {
                LimitCard(bucket: bucket)
            }
        }
    }

    // MARK: - Last 30 days

    private var monthlyCard: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("Last 30 days")
                .cardTitleStyle()
            Spacer()
            Text(formatTokens(dm.snapshot.monthlyTokens))
                .font(.system(size: 13, weight: .bold, design: .rounded))
            Text("tokens  \u{00B7}  \(formatMessages(dm.snapshot.monthlyMessages))")
                .detailStyle()
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    // MARK: - Token breakdown

    private var tokenCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Token breakdown")
                    .cardTitleStyle()
                Spacer()
                rangePicker
            }

            if dm.snapshot.byModel.isEmpty {
                Text("No usage in the last \(windowPhrase(dm.windowHours))")
                    .detailStyle()
                    .padding(.vertical, 2)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(dm.snapshot.formattedTotal)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                    Text("tokens")
                        .detailStyle()
                    Spacer()
                    Text(formatMessages(dm.snapshot.messageCount))
                        .detailStyle()
                }

                // With a single model the bar would be one full block and say nothing.
                if dm.snapshot.byModel.count > 1 {
                    ModelShareBar(models: dm.snapshot.byModel)
                }

                VStack(spacing: 6) {
                    ForEach(dm.snapshot.byModel) { model in
                        modelRow(model)
                    }
                }

                HStack(spacing: 14) {
                    tokenStat("Input", dm.snapshot.inputTokens)
                    tokenStat("Output", dm.snapshot.outputTokens)
                    tokenStat("Cache", dm.snapshot.cacheTokens)
                        .help("Tokens written to and read from the prompt cache")
                    Spacer(minLength: 0)
                }
                .padding(.top, 2)
            }
        }
        .card()
    }

    private func modelRow(_ model: ModelSnapshot) -> some View {
        HStack(spacing: 7) {
            ModelDot(name: model.shortName)
            Text(model.shortName)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
            Spacer()
            Text(model.formattedTotal)
                .font(.system(size: 11))
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private func tokenStat(_ label: String, _ value: Int) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .foregroundStyle(.secondary)
            Text(formatTokens(value))
                .monospacedDigit()
        }
        .font(.system(size: 10))
        .accessibilityElement(children: .combine)
    }

    /// Chooses the window the token counts cover. It sits in the card it changes.
    private var rangePicker: some View {
        SegmentedPicker(
            options: [24, 168, 720].map { (label: windowLabel($0), value: $0) },
            selection: dm.windowHours,
            segmentWidth: 34
        ) { hours in
            dm.setWindow(hours)
        }
    }

    // MARK: - Settings panel

    private var settingsPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Visible sections")
                .cardTitleStyle()

            ReorderableList(settings: settings)

            let hiddenSections = SettingsManager.allSectionIDs.filter { !settings.isVisible($0) }
            if !hiddenSections.isEmpty {
                Text("Hidden")
                    .cardTitleStyle()
                    .padding(.top, 4)

                VStack(spacing: 3) {
                    ForEach(hiddenSections, id: \.self) { sectionID in
                        HiddenRow(
                            label: SettingsManager.sectionLabels[sectionID] ?? sectionID,
                            onToggle: {
                                withAnimation(.easeInOut(duration: 0.2)) { settings.toggle(sectionID) }
                            }
                        )
                    }
                }
            }

            Divider().padding(.vertical, 4)

            Text("Refresh interval")
                .cardTitleStyle()

            SegmentedPicker(
                options: SettingsManager.refreshOptions.map { (label: $0.label, value: $0.seconds) },
                selection: settings.refreshInterval
            ) { seconds in
                settings.refreshInterval = seconds
            }

            Text("Theme")
                .cardTitleStyle()
                .padding(.top, 4)

            SegmentedPicker(
                options: ThemeManager.Preset.allCases.map { (label: $0.rawValue, value: $0) },
                selection: theme.preset
            ) { preset in
                theme.preset = preset
            }

            if theme.preset == .custom {
                VStack(alignment: .leading, spacing: 6) {
                    ColorSwatchRow(label: "Normal",   selected: $theme.customNormal)
                    ColorSwatchRow(label: "Warning",  selected: $theme.customWarning)
                    ColorSwatchRow(label: "Critical", selected: $theme.customCritical)
                }
                .padding(.top, 4)
            }

            Divider().padding(.vertical, 4)

            settingsToggle("Notifications", isOn: $settings.notificationsEnabled)
                .onChange(of: settings.notificationsEnabled) { _, enabled in
                    if enabled { NotificationService.shared.requestPermission() }
                }

            if settings.notificationsEnabled {
                ThresholdSlider(label: "Warn at",     value: $settings.warningThreshold,  color: theme.color(for: .warning))
                ThresholdSlider(label: "Critical at", value: $settings.criticalThreshold, color: theme.color(for: .critical))
            }

            settingsToggle("Launch at login", isOn: $settings.launchAtLogin)
        }
    }

    private func settingsToggle(_ label: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11))
            Spacer()
            Toggle(label, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(spacing: 0) {
            Divider()
                .padding(.bottom, 8)

            HStack(spacing: 4) {
                FooterButton(icon: "arrow.clockwise", label: "Refresh") {
                    Task { await dm.refresh() }
                }

                FooterButton(
                    icon: "binoculars.fill",
                    label: "Watchers",
                    badge: watchers.sessions.isEmpty ? nil : "\(watchers.sessions.count)"
                ) {
                    watchers.isVisible.toggle()
                }

                FooterButton(
                    icon: showSettings ? "xmark" : "gearshape",
                    label: showSettings ? "Close" : "Settings"
                ) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showSettings.toggle()
                    }
                }

                FooterButton(icon: "power", label: "Quit") {
                    NSApplication.shared.terminate(nil)
                }
            }
        }
    }

    // MARK: - Update banner

    private func updateBanner(_ update: AppcastEntry) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 12))
                .foregroundStyle(theme.color(for: .normal))
            VStack(alignment: .leading, spacing: 1) {
                Text("Update available - v\(update.version)")
                    .font(.system(size: 11, weight: .medium))
                Text(updater.isInstalling ? "Downloading..." : "Click to install")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if updater.isInstalling {
                ProgressView()
                    .scaleEffect(0.6)
                    .frame(width: 20, height: 20)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(theme.color(for: .normal).opacity(0.08))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(theme.color(for: .normal).opacity(0.2), lineWidth: 1)
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            guard !updater.isInstalling else { return }
            Task { await updater.downloadAndInstall(update) }
        }
        .padding(.bottom, 8)
    }

    // MARK: - States

    private var rateLimitedBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "clock.badge.exclamationmark")
                .font(.system(size: 10))
                .foregroundStyle(.orange)
            rateLimitedText
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.orange.opacity(0.06))
        )
        .padding(.bottom, 8)
    }

    /// Says when the limits will be fetched again, so a rate limit does not look like a hang.
    private var rateLimitedText: Text {
        if let retry = dm.quotaRetryDate, retry > Date() {
            return Text("Rate limited by the API - limits update at ") + Text(retry, style: .time)
        }
        return Text("Rate limited by the API - showing the last known limits")
    }

    private var loadingView: some View {
        VStack(spacing: 8) {
            ProgressView()
            Text("Loading\u{2026}")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
    }

    private func errorView(_ msg: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .font(.system(size: 14))
            Text(msg)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(3)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.orange.opacity(0.08))
        )
    }
}

// MARK: - Hoverable footer button

struct FooterButton: View {
    let icon: String
    let label: String
    var badge: String? = nil
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: icon)
                        .font(.system(size: 14))
                    if let badge {
                        Text(badge)
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(2)
                            .background(Circle().fill(Color.green))
                            .offset(x: 6, y: -4)
                    }
                }
                Text(label)
                    .font(.system(size: 10))
            }
            .foregroundStyle(Color.primary.opacity(isHovered ? 1.0 : 0.6))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHovered ? Color.primary.opacity(0.08) : Color.clear)
            )
            // Without this only the icon and the text take a click, not the space between them.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

// MARK: - Threshold slider

struct ThresholdSlider: View {
    let label: String
    @Binding var value: Double
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .frame(width: 60, alignment: .leading)
            Slider(value: $value, in: 50...99, step: 5)
                .tint(color)
            Text("\(Int(value))%")
                .font(.system(size: 10))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 32, alignment: .trailing)
        }
    }
}

// MARK: - App icon (menu bar popover)

struct AppIcon: View {
    let size: CGFloat

    var body: some View {
        Image(nsImage: NSImage(named: "AppIcon") ?? NSImage())
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            .shadow(color: .purple.opacity(0.4), radius: size * 0.15)
    }
}

// MARK: - Reorderable list (tap to select, tap to place)

struct ReorderableList: View {
    @ObservedObject var settings: SettingsManager
    @ObservedObject private var theme = ThemeManager.shared
    @State private var selectedID: String?

    private var accent: Color { theme.color(for: .normal) }

    var body: some View {
        VStack(spacing: 3) {
            ForEach(settings.visibleSections, id: \.self) { sectionID in
                let isSelected = selectedID == sectionID
                HStack(spacing: 8) {
                    // Position indicator
                    Image(systemName: isSelected ? "arrow.up.arrow.down" : "line.3.horizontal")
                        .font(.system(size: isSelected ? 9 : 10, weight: .medium))
                        .foregroundStyle(isSelected ? accent : Color.primary.opacity(0.3))
                        .frame(width: 14)

                    Text(SettingsManager.sectionLabels[sectionID] ?? sectionID)
                        .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? accent : Color.primary)

                    Spacer()

                    Button {
                        selectedID = nil
                        withAnimation(.easeInOut(duration: 0.2)) { settings.toggle(sectionID) }
                    } label: {
                        Image(systemName: "eye.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(accent.opacity(0.9))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isSelected ? accent.opacity(0.1) : Color.primary.opacity(0.045))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(isSelected ? accent.opacity(0.35) : Color.clear, lineWidth: 1)
                )
                .contentShape(Rectangle())
                .onTapGesture {
                    handleTap(sectionID)
                }
                .animation(.spring(response: 0.3, dampingFraction: 0.8), value: selectedID)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: settings.visibleSections)
    }

    private func handleTap(_ tappedID: String) {
        if let selected = selectedID {
            if selected == tappedID {
                // Deselect
                selectedID = nil
            } else {
                // Swap positions
                guard let fromIdx = settings.visibleSections.firstIndex(of: selected),
                      let toIdx = settings.visibleSections.firstIndex(of: tappedID)
                else { return }
                selectedID = nil
                settings.move(
                    from: IndexSet(integer: fromIdx),
                    to: toIdx > fromIdx ? toIdx + 1 : toIdx
                )
            }
        } else {
            // Select
            selectedID = tappedID
        }
    }
}

// MARK: - Theme color swatch row

struct ColorSwatchRow: View {
    let label: String
    @Binding var selected: Color

    private let swatches: [Color] = [
        .red, .orange, .yellow, .green, .mint, .teal, .cyan, .blue, .indigo, .purple, .pink, Color(white: 0.6)
    ]

    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .frame(width: 44, alignment: .leading)
            HStack(spacing: 4) {
                ForEach(swatches.indices, id: \.self) { i in
                    let color = swatches[i]
                    Circle()
                        .fill(color)
                        .frame(width: 16, height: 16)
                        .overlay(
                            // The text color, so the ring shows on a light background as well as a dark one.
                            Circle().stroke(Color.primary, lineWidth: isSameColor(color, selected) ? 2 : 0)
                        )
                        .onTapGesture { selected = color }
                }
            }
        }
    }

    private func isSameColor(_ a: Color, _ b: Color) -> Bool {
        guard let a = NSColor(a).usingColorSpace(.sRGB),
              let b = NSColor(b).usingColorSpace(.sRGB) else { return false }
        return abs(a.redComponent   - b.redComponent)   < 0.01 &&
               abs(a.greenComponent - b.greenComponent) < 0.01 &&
               abs(a.blueComponent  - b.blueComponent)  < 0.01
    }
}

// MARK: - Hidden section row

struct HiddenRow: View {
    let label: String
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Spacer()

            Button(action: onToggle) {
                Image(systemName: "eye.slash")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary.opacity(0.5))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.02))
        )
    }
}
