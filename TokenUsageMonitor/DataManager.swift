// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import Foundation
import Combine
import WidgetKit
import OSLog

@MainActor
final class DataManager: ObservableObject {
    @Published var snapshot: UsageSnapshot = .placeholder
    @Published var isLoading = false
    @Published var errorMessage: String? = nil
    @Published var isRateLimited = false
    @Published var windowHours: Int = SettingsManager.shared.windowHours

    private var timer: Timer?
    private var intervalObserver: AnyCancellable?
    private var consecutiveRateLimits = 0

    /// Guards against overlapping refresh calls from timer + notification + manual.
    private var isRefreshing = false

    /// Token totals for every selectable window, from the last pass over the logs.
    /// Keeping all of them makes switching windows instant and free of network calls.
    private var usageByWindow: [Int: UsageSnapshot] = [:]

    init() {
        loadFromFile()
        Task { await refresh() }
        startTimer()

        // Restart timer when user changes refresh interval
        intervalObserver = SettingsManager.shared.$refreshInterval
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor in self?.startTimer() }
            }
    }

    // MARK: - Title for menu bar

    var titleLabel: String {
        if let primary = snapshot.primaryBucket {
            return String(format: "%.0f%%", primary.utilization)
        }
        if isLoading && snapshot.lastUpdated == .distantPast { return "\u{2026}" }
        return snapshot.formattedTotal
    }

    // MARK: - Refresh

    func refresh() async {
        // Prevent overlapping refreshes - drop this one if another is already running
        guard !isRefreshing else {
            Logger.data.debug("Refresh skipped - another refresh is in progress")
            return
        }
        isRefreshing = true
        isLoading = true

        // One pass over the logs yields every window. Which one is shown is decided only
        // when the snapshot is built, so a window picked while this runs is honoured.
        let parseTask = Task.detached(priority: .utility) {
            parseUsage(windows: Constants.Time.validWindows)
        }

        let fetchResult = await fetchBuckets()
        usageByWindow = await parseTask.value

        // Update rate-limited flag based on this fetch
        switch fetchResult {
        case .success(let buckets):
            Logger.data.info("Refresh succeeded - \(buckets.count) bucket(s)")
            consecutiveRateLimits = 0
            isRateLimited = false
            errorMessage = nil
            snapshot = makeSnapshot(buckets: buckets)
            let settings = SettingsManager.shared
            if settings.notificationsEnabled {
                NotificationService.shared.check(
                    buckets: buckets,
                    warningAt: settings.warningThreshold,
                    criticalAt: settings.criticalThreshold
                )
            }
        case .rateLimited:
            consecutiveRateLimits += 1
            Logger.data.warning("Rate limited (consecutive: \(self.consecutiveRateLimits))")
            isRateLimited = true
            errorMessage = nil
            snapshot = makeSnapshot(buckets: snapshot.buckets)
            startTimer() // restart with backoff delay
        case .error(let msg):
            Logger.data.error("Refresh error: \(msg)")
            consecutiveRateLimits = 0
            isRateLimited = false
            errorMessage = msg
            snapshot = makeSnapshot(buckets: snapshot.buckets)
        }

        isLoading = false
        isRefreshing = false
        saveToFile(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    func setWindow(_ hours: Int) {
        windowHours = hours
        SettingsManager.shared.windowHours = hours

        guard usageByWindow[hours] != nil else {
            // Nothing parsed yet: the refresh that is running, or this one, picks the window up.
            Task { await refresh() }
            return
        }
        snapshot = makeSnapshot(buckets: snapshot.buckets, lastUpdated: snapshot.lastUpdated)
        saveToFile(snapshot)
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - OAuth fetch

    private enum FetchResult {
        case success([QuotaBucket])
        case rateLimited
        case error(String)
    }

    private func fetchBuckets() async -> FetchResult {
        do {
            let creds = try OAuthManager.shared.loadCredentials()
            let buckets = try await UsageAPI.fetchBuckets(accessToken: creds.accessToken)
            return .success(buckets)
        } catch UsageAPIError.rateLimited {
            return .rateLimited
        } catch UsageAPIError.unauthorized {
            // Claude Code may have refreshed the token in the keychain since we read it.
            // Reload credentials and retry once before giving up.
            guard let fresh = try? OAuthManager.shared.loadCredentials(),
                  !fresh.isExpired else {
                return .error("Session expired. Run claude in Terminal to refresh it.")
            }
            do {
                let buckets = try await UsageAPI.fetchBuckets(accessToken: fresh.accessToken)
                return .success(buckets)
            } catch {
                return .error("Session expired. Run claude in Terminal to refresh it.")
            }
        } catch {
            return .error(error.localizedDescription)
        }
    }

    /// Combines quota buckets with the token totals of the window that is selected right now.
    private func makeSnapshot(buckets: [QuotaBucket], lastUpdated: Date = Date()) -> UsageSnapshot {
        let tokenData   = usageByWindow[windowHours] ?? .placeholder
        let monthlyData = usageByWindow[Constants.Time.hours30d] ?? .placeholder
        return UsageSnapshot(
            buckets:         sortedBuckets(buckets),
            totalTokens:     tokenData.totalTokens,
            inputTokens:     tokenData.inputTokens,
            outputTokens:    tokenData.outputTokens,
            messageCount:    tokenData.messageCount,
            byModel:         tokenData.byModel,
            windowHours:     windowHours,
            lastUpdated:     lastUpdated,
            monthlyTokens:   monthlyData.totalTokens,
            monthlyMessages: monthlyData.messageCount
        )
    }

    // MARK: - Persistence

    private func startTimer() {
        timer?.invalidate()
        let base = TimeInterval(SettingsManager.shared.refreshInterval)
        // Exponential backoff after consecutive 429s: 5m -> 10m -> 20m, capped at 30m
        let interval = consecutiveRateLimits > 0
            ? min(base * pow(2.0, Double(consecutiveRateLimits)), Constants.Refresh.maxBackoffSeconds)
            : base
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in await self.refresh() }
        }
    }

    private func saveToFile(_ s: UsageSnapshot) {
        guard let url  = sharedSnapshotURL(),
              let data = try? JSONEncoder().encode(s) else {
            Logger.data.error("Failed to encode or locate snapshot URL for saving")
            return
        }
        do {
            try data.write(to: url, options: .atomic)
            Logger.data.debug("Snapshot saved to shared container")
        } catch {
            Logger.data.error("Failed to write snapshot: \(error.localizedDescription)")
        }
    }

    private func loadFromFile() {
        guard let url   = sharedSnapshotURL(),
              let data  = try? Data(contentsOf: url),
              var saved = try? JSONDecoder().decode(UsageSnapshot.self, from: data)
        else {
            Logger.data.debug("No cached snapshot found - starting fresh")
            return
        }
        saved.buckets = sortedBuckets(saved.buckets)
        snapshot = saved
    }
}
