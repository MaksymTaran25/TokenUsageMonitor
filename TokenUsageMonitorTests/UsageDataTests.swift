// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import XCTest

final class UsageDataTests: XCTestCase {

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
