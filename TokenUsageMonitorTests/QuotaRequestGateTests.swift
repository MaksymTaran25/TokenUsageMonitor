// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import XCTest

/// When the usage endpoint may be asked: not while it is rate limiting, and not twice in a row.
final class QuotaRequestGateTests: XCTestCase {

    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let fiveMinutes: TimeInterval = 300

    private func after(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    func testNewGate_allowsARequest() {
        XCTAssertTrue(QuotaRequestGate().allowsRequest(at: start))
    }

    // MARK: - Rate limited

    func testRateLimit_withRetryAfter_blocksUntilThatTime() {
        var gate = QuotaRequestGate()
        gate.recordRateLimit(retryAfter: 185, baseInterval: fiveMinutes, at: start)

        XCTAssertEqual(gate.blockedUntil, after(185))
        XCTAssertFalse(gate.allowsRequest(at: after(1)))
        XCTAssertFalse(gate.allowsRequest(at: after(184)))
        XCTAssertTrue(gate.allowsRequest(at: after(185)))
        XCTAssertTrue(gate.allowsRequest(at: after(186)))
    }

    func testRateLimit_withoutRetryAfter_doublesTheUsualIntervalUpToTheCap() {
        var gate = QuotaRequestGate()
        gate.recordRateLimit(retryAfter: nil, baseInterval: fiveMinutes, at: start)
        XCTAssertEqual(gate.blockedUntil, after(600))

        gate.recordRateLimit(retryAfter: nil, baseInterval: fiveMinutes, at: start)
        XCTAssertEqual(gate.blockedUntil, after(1200))

        gate.recordRateLimit(retryAfter: nil, baseInterval: fiveMinutes, at: start)
        XCTAssertEqual(gate.blockedUntil, after(Constants.Refresh.maxBackoffSeconds))
        XCTAssertEqual(gate.consecutiveRateLimits, 3)
    }

    func testRateLimit_retryAfterIsKeptWithinSensibleBounds() {
        var gate = QuotaRequestGate()
        gate.recordRateLimit(retryAfter: 0, baseInterval: fiveMinutes, at: start)
        XCTAssertEqual(gate.blockedUntil, after(Constants.Refresh.minRetrySeconds))

        gate.recordRateLimit(retryAfter: 86_400, baseInterval: fiveMinutes, at: start)
        XCTAssertEqual(gate.blockedUntil, after(Constants.Refresh.maxBackoffSeconds))
    }

    func testRateLimit_clockSetBack_doesNotBlockForever() {
        var gate = QuotaRequestGate()
        gate.recordRateLimit(retryAfter: 185, baseInterval: fiveMinutes, at: start)
        // A day earlier by the clock: the block would last far longer than any this gate sets.
        XCTAssertTrue(gate.allowsRequest(at: after(-86_400)))
    }

    // MARK: - Recovering

    func testSuccess_liftsTheBlockAndResetsTheCount() {
        var gate = QuotaRequestGate()
        gate.recordRateLimit(retryAfter: nil, baseInterval: fiveMinutes, at: start)
        gate.recordSuccess(at: after(600))

        XCTAssertNil(gate.blockedUntil)
        XCTAssertEqual(gate.consecutiveRateLimits, 0)

        gate.recordRateLimit(retryAfter: nil, baseInterval: fiveMinutes, at: after(900))
        XCTAssertEqual(gate.blockedUntil, after(900 + 600), "the delay starts over after a success")
    }

    func testOtherFailure_liftsTheBlock() {
        var gate = QuotaRequestGate()
        gate.recordRateLimit(retryAfter: 185, baseInterval: fiveMinutes, at: start)
        gate.recordFailure()

        XCTAssertNil(gate.blockedUntil)
        XCTAssertTrue(gate.allowsRequest(at: after(1)))
    }

    // MARK: - Spacing after an answer

    func testSuccess_skipsARepeatedRequestForAShortWhile() {
        var gate = QuotaRequestGate()
        gate.recordSuccess(at: start)

        XCTAssertFalse(gate.allowsRequest(at: after(1)))
        XCTAssertFalse(gate.allowsRequest(at: after(Constants.API.minimumSpacingSeconds - 1)))
        XCTAssertTrue(gate.allowsRequest(at: after(Constants.API.minimumSpacingSeconds)))
    }

    func testFailure_doesNotDelayTheNextRequest() {
        var gate = QuotaRequestGate()
        gate.recordSuccess(at: start)
        gate.recordFailure()

        XCTAssertTrue(gate.allowsRequest(at: after(1)), "after an error a retry may go at once")
    }
}
