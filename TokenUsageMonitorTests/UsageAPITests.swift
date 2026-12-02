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
}
