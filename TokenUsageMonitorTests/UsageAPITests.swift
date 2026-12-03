// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import XCTest

/// The usage endpoint is undocumented, so these tests pin down every response
/// shape the app has had to cope with.
final class UsageAPITests: XCTestCase {

    private func buckets(_ json: String) throws -> [QuotaBucket] {
        try UsageAPI.parseBuckets(Data(json.utf8))
    }

    // MARK: - Response shapes

    func testParseBuckets_objectKeyedByName_sortedShortestWindowFirst() throws {
        let result = try buckets("""
        {
          "seven_day": {"utilization": 41.5, "resets_at": "2026-04-08T12:00:00Z"},
          "five_hour": {"utilization": 12,   "resets_at": "2026-04-02T17:30:00.123Z"}
        }
        """)
        XCTAssertEqual(result.map(\.name), ["five_hour", "seven_day"])
        XCTAssertEqual(result[0].utilization, 12)
        XCTAssertEqual(result[1].utilization, 41.5)
        XCTAssertNotNil(result[0].resetsAt, "fractional-second timestamps should parse")
        XCTAssertNotNil(result[1].resetsAt, "whole-second timestamps should parse")
    }

    func testParseBuckets_arrayOfNamedBuckets() throws {
        let result = try buckets("""
        [{"type": "seven_day", "utilization": 80}, {"name": "five_hour", "utilization": 5}]
        """)
        XCTAssertEqual(result.map(\.name), ["five_hour", "seven_day"])
    }

    func testParseBuckets_skipsMembersThatAreNotBuckets() throws {
        let result = try buckets("""
        {
          "five_hour": {"utilization": 30},
          "seven_day_opus": null,
          "extra_usage": {"is_enabled": false},
          "updated_at": "2026-04-02T12:00:00Z"
        }
        """)
        XCTAssertEqual(result.map(\.name), ["five_hour"])
    }

    // MARK: - The limits array

    /// What the endpoint returned in December 2026, cut down to one member of each kind.
    private let responseWithLimits = """
    {
      "five_hour": {"utilization": 43.0, "utilization_precise": 42.1, "resets_at": "2026-12-03T02:30:00.804670+00:00"},
      "seven_day": {"utilization": 14.0, "utilization_precise": 13.8, "resets_at": "2026-12-05T02:00:00.804697+00:00"},
      "seven_day_opus": null,
      "extra_usage": {"is_enabled": false, "utilization": null},
      "spend": {"percent": 0, "enabled": false},
      "seven_day_breakdown": {"rows": [{"key": "claude_code", "percent": 85}]},
      "limits": [
        {"kind": "session", "group": "session", "percent": 43,
         "resets_at": "2026-12-03T02:30:00.804670+00:00", "scope": null},
        {"kind": "weekly_all", "group": "weekly", "percent": 14,
         "resets_at": "2026-12-05T02:00:00.804697+00:00", "scope": null},
        {"kind": "weekly_scoped", "group": "weekly", "percent": 26,
         "resets_at": "2026-12-05T02:00:00.804894+00:00",
         "scope": {"model": {"id": null, "display_name": "Fable"}, "surface": null}}
      ]
    }
    """

    func testParseBuckets_limitsArray_addsTheWeeklyLimitForOneModel() throws {
        let result = try buckets(responseWithLimits)
        XCTAssertEqual(result.map(\.name), ["five_hour", "seven_day", "seven_day_fable"])
        XCTAssertEqual(result.map(\.utilization), [43, 14, 26])
        XCTAssertEqual(result[2].displayName, "Weekly · Fable")
        XCTAssertEqual(result[2].resetsAt, parseISO8601("2026-12-05T02:00:00.804894+00:00"))
        XCTAssertNotNil(result[2].resetsAt, "six fractional digits and a numeric offset should parse")
    }

    func testParseBuckets_limitsArrayAlone_suppliesSessionAndWeekly() throws {
        let result = try buckets("""
        {"limits": [
          {"kind": "weekly_all", "percent": 14.5},
          {"kind": "session", "percent": 43, "resets_at": "2026-12-03T02:30:00Z"}
        ]}
        """)
        XCTAssertEqual(result.map(\.name), ["five_hour", "seven_day"])
        XCTAssertEqual(result.map(\.utilization), [43, 14.5])
        XCTAssertNotNil(result[0].resetsAt)
        XCTAssertNil(result[1].resetsAt)
    }

    func testParseBuckets_keyedBucket_winsOverTheSameLimit() throws {
        let result = try buckets("""
        {
          "five_hour": {"utilization": 43},
          "seven_day_opus": {"utilization": 60},
          "limits": [
            {"kind": "session", "percent": 99},
            {"kind": "weekly_scoped", "percent": 99, "scope": {"model": {"display_name": "Opus"}}}
          ]
        }
        """)
        XCTAssertEqual(result.map(\.name), ["five_hour", "seven_day_opus"])
        XCTAssertEqual(result.map(\.utilization), [43, 60])
    }

    func testParseBuckets_modelNameWithSpaces_makesOneName() throws {
        let result = try buckets("""
        {"limits": [{"kind": "weekly_scoped", "percent": 5, "scope": {"model": {"display_name": "Opus 5"}}}]}
        """)
        XCTAssertEqual(result.map(\.name), ["seven_day_opus_5"])
        XCTAssertEqual(result[0].displayName, "Weekly · Opus 5")
    }

    func testParseBuckets_limitsThatCannotBeNamed_areSkipped() throws {
        let result = try buckets("""
        {
          "five_hour": {"utilization": 1},
          "limits": [
            {"kind": "weekly_scoped", "percent": 50, "scope": null},
            {"kind": "weekly_scoped", "percent": 50, "scope": {"model": {"display_name": ""}}},
            {"kind": "weekly_scoped", "percent": 50, "scope": {"surface": "cowork"}},
            {"kind": "something_new", "percent": 50},
            {"kind": "weekly_all"},
            "not an object"
          ]
        }
        """)
        XCTAssertEqual(result.map(\.name), ["five_hour"])
    }

    func testParseBuckets_objectWithAPercentButNoUtilization_isNotABucket() throws {
        // "spend" carries a percent of its own; it is not one of the usage limits.
        let result = try buckets(responseWithLimits)
        XCTAssertFalse(result.contains { $0.name == "spend" || $0.name == "seven_day_breakdown" })
    }

    // MARK: - Field variants

    func testParseBuckets_alternativeUtilizationFields() throws {
        let result = try buckets("""
        {"five_hour": {"used_percentage": 55}, "seven_day": {"percent_used": 7.25}}
        """)
        XCTAssertEqual(result.first { $0.name == "five_hour" }?.utilization, 55)
        XCTAssertEqual(result.first { $0.name == "seven_day" }?.utilization, 7.25)
    }

    func testParseBuckets_epochResetTimes_secondsAndMilliseconds() throws {
        let result = try buckets("""
        {"five_hour": {"utilization": 1, "resets_at": 1775131200},
         "seven_day": {"utilization": 1, "resets_at": 1775131200000}}
        """)
        let expected = Date(timeIntervalSince1970: 1_775_131_200)
        XCTAssertEqual(result[0].resetsAt, expected)
        XCTAssertEqual(result[1].resetsAt, expected)
    }

    func testParseBuckets_missingResetTime_isNil() throws {
        let result = try buckets(#"{"five_hour": {"utilization": 9}}"#)
        XCTAssertNil(result[0].resetsAt)
        XCTAssertEqual(result[0].resetLabel, "")
    }

    // MARK: - Failures

    func testParseBuckets_noRecognizableBuckets_throwsNoData() {
        XCTAssertThrowsError(try buckets(#"{"error": {"message": "nope"}}"#)) { error in
            guard case UsageAPIError.noData = error else {
                return XCTFail("expected .noData, got \(error)")
            }
        }
    }

    func testParseBuckets_invalidJSON_throwsParseError() {
        XCTAssertThrowsError(try buckets("<html>502 Bad Gateway</html>")) { error in
            guard case UsageAPIError.parseError = error else {
                return XCTFail("expected .parseError, got \(error)")
            }
        }
    }

    // MARK: - Request identity

    func testUserAgent_namesTheAppAndItsRepository() {
        XCTAssertTrue(UsageAPI.userAgent.hasPrefix("TokenUsageMonitor/"))
        XCTAssertTrue(UsageAPI.userAgent.contains("github.com/MaksymTaran25/TokenUsageMonitor"))
    }

    // MARK: - Retry-After

    func testRetryAfter_seconds() {
        XCTAssertEqual(UsageAPI.retryAfter(from: "185"), 185)
        XCTAssertEqual(UsageAPI.retryAfter(from: " 30 "), 30)
        XCTAssertEqual(UsageAPI.retryAfter(from: "0"), 0)
    }

    func testRetryAfter_httpDate_isTheTimeLeftUntilIt() {
        let now = Date(timeIntervalSince1970: 1_796_274_000)   // Thu, 03 Dec 2026 05:00:00 GMT
        XCTAssertEqual(UsageAPI.retryAfter(from: "Thu, 03 Dec 2026 05:02:00 GMT", now: now), 120)
        // A date that has passed means "now", not a negative wait.
        XCTAssertEqual(UsageAPI.retryAfter(from: "Thu, 03 Dec 2026 04:59:00 GMT", now: now), 0)
    }

    func testRetryAfter_missingOrUnreadable_isNil() {
        XCTAssertNil(UsageAPI.retryAfter(from: nil))
        XCTAssertNil(UsageAPI.retryAfter(from: ""))
        XCTAssertNil(UsageAPI.retryAfter(from: "soon"))
        XCTAssertNil(UsageAPI.retryAfter(from: "-5"))
        XCTAssertNil(UsageAPI.retryAfter(from: "nan"))
        XCTAssertNil(UsageAPI.retryAfter(from: "inf"))
    }
}
