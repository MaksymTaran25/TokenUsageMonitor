// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import XCTest

final class UsageDataTests: XCTestCase {

    // MARK: - Where the app and the widgets share the snapshot

    func testSharedSnapshotURL_isInTheAppsOwnSupportFolder() throws {
        let path = try XCTUnwrap(sharedSnapshotURL()).path
        XCTAssertTrue(path.hasSuffix("/Library/Application Support/TokenUsageMonitor/widget-data.json"), path)
        // Not in a sandbox container: macOS guards those against apps of another signer.
        XCTAssertFalse(path.contains("/Library/Containers/"), path)
    }

    /// The sandboxed widget may only read the folder its entitlements name, so that
    /// folder has to be the one the app writes to.
    func testWidgetEntitlement_namesTheSnapshotFolder() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let file = repo.appendingPathComponent(
            "TokenUsageMonitorWidgetExtension/TokenUsageMonitorWidgetExtension.entitlements")
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil)
        let entitlements = try XCTUnwrap(plist as? [String: Any])
        let readable = try XCTUnwrap(
            entitlements["com.apple.security.temporary-exception.files.home-relative-path.read-only"] as? [String])

        XCTAssertEqual(readable, ["/" + snapshotFolder + "/"])
        XCTAssertEqual(entitlements["com.apple.security.app-sandbox"] as? Bool, true)
    }

    // MARK: - formatTokens

    func testFormatTokens_belowThousand() {
        XCTAssertEqual(formatTokens(0), "0")
        XCTAssertEqual(formatTokens(999), "999")
    }

    func testFormatTokens_thousands() {
        XCTAssertEqual(formatTokens(1_000), "1k")
        XCTAssertEqual(formatTokens(15_500), "16k")
        XCTAssertEqual(formatTokens(999_499), "999k")
    }

    func testFormatTokens_millions() {
        XCTAssertEqual(formatTokens(1_000_000), "1.0M")
        XCTAssertEqual(formatTokens(1_500_000), "1.5M")
        XCTAssertEqual(formatTokens(156_300_000), "156.3M")
        XCTAssertEqual(formatTokens(999_949_999), "999.9M")
    }

    func testFormatTokens_billions() {
        XCTAssertEqual(formatTokens(1_000_000_000), "1.00B")
        XCTAssertEqual(formatTokens(1_249_229_222), "1.25B")
        XCTAssertEqual(formatTokens(12_500_000_000), "12.50B")
    }

    func testFormatTokens_neverShowsAThousandOfTheSmallerUnit() {
        XCTAssertEqual(formatTokens(999_500), "1.0M")
        XCTAssertEqual(formatTokens(999_999), "1.0M")
        XCTAssertEqual(formatTokens(999_950_000), "1.00B")
        XCTAssertEqual(formatTokens(999_999_999), "1.00B")
    }

    // MARK: - isVersion(_:newerThan:)

    func testIsVersion_comparesNumerically() {
        XCTAssertTrue(isVersion("1.2.0",  newerThan: "1.1.0"))
        XCTAssertTrue(isVersion("1.10.0", newerThan: "1.9.3"))
        XCTAssertTrue(isVersion("2.0",    newerThan: "1.99.99"))
        XCTAssertFalse(isVersion("1.1.0", newerThan: "1.2.0"))
    }

    func testIsVersion_equalVersions_notNewer() {
        XCTAssertFalse(isVersion("1.2.0", newerThan: "1.2.0"))
        XCTAssertFalse(isVersion("1.2",   newerThan: "1.2.0"))
        XCTAssertFalse(isVersion("1.2.0", newerThan: "1.2"))
    }

    func testIsVersion_toleratesSuffixesAndJunk() {
        XCTAssertTrue(isVersion("1.3.0-beta", newerThan: "1.2.9"))
        XCTAssertFalse(isVersion("",          newerThan: "1.0.0"))
        XCTAssertTrue(isVersion("1.0.1",      newerThan: ""))
    }

    // MARK: - sortedBuckets

    func testSortedBuckets_shortestWindowFirst_unknownLast() {
        let sorted = sortedBuckets([
            makeBucket("mystery"), makeBucket("extra_usage"),
            makeBucket("seven_day"), makeBucket("five_hour"),
        ])
        XCTAssertEqual(sorted.map(\.name), ["five_hour", "seven_day", "extra_usage", "mystery"])
    }

    func testSortedBuckets_weeklyLimitsStayTogether_tiesGoByName() {
        let sorted = sortedBuckets([
            makeBucket("zebra"), makeBucket("extra_usage"), makeBucket("seven_day_sonnet"),
            makeBucket("seven_day"), makeBucket("alpha"), makeBucket("seven_day_fable"), makeBucket("five_hour"),
        ])
        XCTAssertEqual(sorted.map(\.name), [
            "five_hour", "seven_day", "seven_day_fable", "seven_day_sonnet", "extra_usage", "alpha", "zebra",
        ])
    }

    // MARK: - QuotaBucket.displayName

    func testBucketDisplayName_knownKeys() {
        XCTAssertEqual(makeBucket("five_hour").displayName,   "Current session")
        XCTAssertEqual(makeBucket("seven_day").displayName,   "Weekly limits")
        XCTAssertEqual(makeBucket("extra_usage").displayName, "Extra usage")
    }

    func testBucketDisplayName_weeklyLimitForOneModel() {
        XCTAssertEqual(makeBucket("seven_day_fable").displayName,  "Weekly · Fable")
        XCTAssertEqual(makeBucket("seven_day_opus").displayName,   "Weekly · Opus")
        XCTAssertEqual(makeBucket("seven_day_opus_5").displayName, "Weekly · Opus 5")
        XCTAssertTrue(makeBucket("seven_day_fable").isScopedWeekly)
        XCTAssertFalse(makeBucket("seven_day").isScopedWeekly)
        XCTAssertFalse(makeBucket("five_hour").isScopedWeekly)
    }

    func testBucketDisplayName_unknownKey_isHumanized() {
        XCTAssertEqual(makeBucket("custom_limit").displayName, "Custom limit")
        XCTAssertEqual(makeBucket("monthly").displayName,      "Monthly")
    }

    // MARK: - QuotaBucket.scopeName

    func testBucketScopeName_weeklyLimits_sayWhatTheyCover() {
        XCTAssertEqual(makeBucket("seven_day").scopeName,        "All models")
        XCTAssertEqual(makeBucket("seven_day_fable").scopeName,  "Fable")
        XCTAssertEqual(makeBucket("seven_day_opus_5").scopeName, "Opus 5")
    }

    func testBucketScopeName_otherLimits_keepTheirName() {
        XCTAssertEqual(makeBucket("five_hour").scopeName,   "Current session")
        XCTAssertEqual(makeBucket("extra_usage").scopeName, "Extra usage")
    }

    // MARK: - QuotaBucket.resetLabel

    func testResetLabel_usesTheTwoLargestUnits() {
        XCTAssertEqual(resetLabel(in: 47 * 3600 + 34 * 60), "Resets in 1d 23h")
        XCTAssertEqual(resetLabel(in: 6 * 86400 + 59 * 60), "Resets in 6d 0h")
        XCTAssertEqual(resetLabel(in: 4 * 3600 + 56 * 60),  "Resets in 4h 56m")
        XCTAssertEqual(resetLabel(in: 3600),                "Resets in 1h 0m")
        XCTAssertEqual(resetLabel(in: 8 * 60 + 59),         "Resets in 8m")
    }

    func testResetLabel_changesUnitExactlyAtTheBoundary() {
        XCTAssertEqual(resetLabel(in: 24 * 3600 - 1), "Resets in 23h 59m")
        XCTAssertEqual(resetLabel(in: 24 * 3600),     "Resets in 1d 0h")
        XCTAssertEqual(resetLabel(in: 3600 - 1),      "Resets in 59m")
    }

    func testResetLabel_lessThanAMinuteLeft_orPast_isResettingSoon() {
        XCTAssertEqual(resetLabel(in: 59),   "Resetting soon")
        XCTAssertEqual(resetLabel(in: 0),    "Resetting soon")
        XCTAssertEqual(resetLabel(in: -300), "Resetting soon")
    }

    func testResetLabel_withoutAResetTime_isEmpty() {
        XCTAssertEqual(makeBucket("five_hour").resetLabel(now: Date()), "")
    }

    // MARK: - QuotaBucket.status

    func testBucketStatus_normal() {
        XCTAssertEqual(makeBucket("session", utilization: 0).status,  .normal)
        XCTAssertEqual(makeBucket("session", utilization: 59).status, .normal)
    }

    func testBucketStatus_warning() {
        XCTAssertEqual(makeBucket("session", utilization: 60).status, .warning)
        XCTAssertEqual(makeBucket("session", utilization: 84).status, .warning)
    }

    func testBucketStatus_critical() {
        XCTAssertEqual(makeBucket("session", utilization: 85).status,  .critical)
        XCTAssertEqual(makeBucket("session", utilization: 100).status, .critical)
    }

    // MARK: - ModelSnapshot.shortName

    func testShortName_opusWithVersion() {
        let m = makeModel("claude-opus-4-6")
        XCTAssertEqual(m.shortName, "Opus 4.6")
    }

    func testShortName_sonnetWithVersion() {
        let m = makeModel("claude-sonnet-4-6")
        XCTAssertEqual(m.shortName, "Sonnet 4.6")
    }

    func testShortName_haikuWithVersion() {
        let m = makeModel("claude-haiku-4-5-20251001")
        XCTAssertEqual(m.shortName, "Haiku 4.5")
    }

    func testShortName_anyClaudeFamily() {
        XCTAssertEqual(makeModel("claude-fable-5-2").shortName, "Fable 5.2")
        XCTAssertEqual(makeModel("claude-mythos-5-2-20261101").shortName, "Mythos 5.2")
    }

    func testShortName_olderNaming_versionBeforeFamily() {
        XCTAssertEqual(makeModel("claude-3-5-sonnet-20241022").shortName, "Sonnet 3.5")
        XCTAssertEqual(makeModel("claude-3-opus-20240229").shortName, "Opus 3")
    }

    func testShortName_singleVersionNumberAndProviderPrefix() {
        XCTAssertEqual(makeModel("claude-opus-4-20250514").shortName, "Opus 4")
        XCTAssertEqual(makeModel("us.anthropic.claude-opus-4-6-v1:0").shortName, "Opus 4.6")
    }

    func testShortName_unknownModel_returnsRaw() {
        XCTAssertEqual(makeModel("gpt-4o").shortName, "gpt-4o")
        XCTAssertEqual(makeModel("<synthetic>").shortName, "<synthetic>")
        XCTAssertEqual(makeModel("claude-").shortName, "claude-")
    }

    // MARK: - UsageSnapshot.primaryBucket

    func testPrimaryBucket_prefersFiveHourWindow() {
        let sevenDay = makeBucket("seven_day", utilization: 50)
        let fiveHour = makeBucket("five_hour", utilization: 10)
        let snap = makeSnapshot(buckets: [sevenDay, fiveHour])
        XCTAssertEqual(snap.primaryBucket?.name, "five_hour")
    }

    func testPrimaryBucket_fallsBackToFirst() {
        let fiveHour = makeBucket("five_hour", utilization: 10)
        let sevenDay = makeBucket("seven_day", utilization: 75)
        let snap = makeSnapshot(buckets: [fiveHour, sevenDay])
        XCTAssertEqual(snap.primaryBucket?.name, "five_hour")
    }

    func testPrimaryBucket_emptyBuckets_returnsNil() {
        let snap = makeSnapshot(buckets: [])
        XCTAssertNil(snap.primaryBucket)
    }

    // MARK: - UsageSnapshot.cacheTokens

    func testCacheTokens_isWhatIsNeitherInputNorOutput() {
        var snapshot = makeSnapshot(buckets: [])
        snapshot.totalTokens = 39_300_000
        snapshot.inputTokens = 380
        snapshot.outputTokens = 370_000
        XCTAssertEqual(snapshot.cacheTokens, 38_929_620)
        XCTAssertEqual(snapshot.inputTokens + snapshot.outputTokens + snapshot.cacheTokens, snapshot.totalTokens)
    }

    func testCacheTokens_neverNegative() {
        var snapshot = makeSnapshot(buckets: [])
        snapshot.totalTokens = 10
        snapshot.inputTokens = 8
        snapshot.outputTokens = 8
        XCTAssertEqual(snapshot.cacheTokens, 0)
    }

    // MARK: - topModels

    func testTopModels_allFit_unchanged() {
        let models = makeModels([50, 30, 20])
        XCTAssertEqual(topModels(models, rows: 3).map(\.model), models.map(\.model))
        XCTAssertEqual(topModels(models, rows: 5).map(\.model), models.map(\.model))
    }

    func testTopModels_tooMany_foldsTheRestIntoOneRow() {
        let rows = topModels(makeModels([50, 30, 15, 4, 1]), rows: 3)
        XCTAssertEqual(rows.map(\.model), ["claude-model-0", "claude-model-1", "3 others"])
        XCTAssertEqual(rows.map(\.totalTokens), [50, 30, 20])
        XCTAssertEqual(rows[2].messageCount, 3)
        XCTAssertEqual(rows[2].shortName, "3 others")
        XCTAssertEqual(rows.reduce(0) { $0 + $1.totalTokens }, 100, "the rows still account for every token")
    }

    func testTopModels_singleRow_isTheLargestModel() {
        XCTAssertEqual(topModels(makeModels([50, 30, 20]), rows: 1).map(\.model), ["claude-model-0"])
    }

    func testTopModels_noRows_orNoModels_isEmpty() {
        XCTAssertTrue(topModels(makeModels([50, 30]), rows: 0).isEmpty)
        XCTAssertTrue(topModels([], rows: 3).isEmpty)
    }

    // MARK: - Labels

    func testWindowLabelAndPhrase() {
        XCTAssertEqual([24, 168, 720].map(windowLabel),  ["24h", "7d", "30d"])
        XCTAssertEqual([24, 168, 720].map(windowPhrase), ["24 hours", "7 days", "30 days"])
    }

    func testFormatMessages_singularAndPlural() {
        XCTAssertEqual(formatMessages(0), "0 messages")
        XCTAssertEqual(formatMessages(1), "1 message")
        XCTAssertEqual(formatMessages(2), "2 messages")
        XCTAssertEqual(formatMessages(4338), "\(4338.formatted()) messages")
    }

    // MARK: - UsageSnapshot JSON round-trip

    func testSnapshotCodable_roundTrip() throws {
        let original = UsageSnapshot(
            buckets:         [makeBucket("five_hour", utilization: 44)],
            totalTokens:     1_000_000,
            inputTokens:     17_000,
            outputTokens:    418_000,
            messageCount:    2151,
            byModel:         [makeModel("claude-opus-4-6")],
            windowHours:     24,
            lastUpdated:     Date(timeIntervalSince1970: 0),
            monthlyTokens:   200_000_000,
            monthlyMessages: 2484
        )

        let data     = try JSONEncoder().encode(original)
        let decoded  = try JSONDecoder().decode(UsageSnapshot.self, from: data)

        XCTAssertEqual(decoded.totalTokens,     original.totalTokens)
        XCTAssertEqual(decoded.inputTokens,     original.inputTokens)
        XCTAssertEqual(decoded.outputTokens,    original.outputTokens)
        XCTAssertEqual(decoded.messageCount,    original.messageCount)
        XCTAssertEqual(decoded.windowHours,     original.windowHours)
        XCTAssertEqual(decoded.monthlyTokens,   original.monthlyTokens)
        XCTAssertEqual(decoded.monthlyMessages, original.monthlyMessages)
        XCTAssertEqual(decoded.buckets.first?.name,        "five_hour")
        XCTAssertEqual(decoded.buckets.first?.utilization, 44)
        XCTAssertEqual(decoded.byModel.first?.model,       "claude-opus-4-6")
    }

    // MARK: - Helpers

    private func makeBucket(_ name: String, utilization: Double = 0) -> QuotaBucket {
        QuotaBucket(name: name, utilization: utilization, resetsAt: nil)
    }

    /// The label of a limit that resets `seconds` from a fixed moment.
    private func resetLabel(in seconds: TimeInterval) -> String {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        return QuotaBucket(name: "seven_day", utilization: 0, resetsAt: now.addingTimeInterval(seconds)).resetLabel(now: now)
    }

    /// One model per total, each with one message.
    private func makeModels(_ totals: [Int]) -> [ModelSnapshot] {
        totals.enumerated().map { index, total in
            ModelSnapshot(model: "claude-model-\(index)", totalTokens: total, inputTokens: 0, outputTokens: 0, messageCount: 1)
        }
    }

    private func makeModel(_ model: String) -> ModelSnapshot {
        ModelSnapshot(model: model, totalTokens: 0, inputTokens: 0, outputTokens: 0, messageCount: 0)
    }

    private func makeSnapshot(buckets: [QuotaBucket]) -> UsageSnapshot {
        UsageSnapshot(
            buckets: buckets, totalTokens: 0, inputTokens: 0,
            outputTokens: 0, messageCount: 0, byModel: [],
            windowHours: 24, lastUpdated: .now,
            monthlyTokens: 0, monthlyMessages: 0
        )
    }
}
