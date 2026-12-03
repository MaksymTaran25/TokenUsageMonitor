// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import Foundation

/// Decides when the usage endpoint may be asked again.
///
/// The endpoint answers 429 when it is asked too often and names a wait in `Retry-After`.
/// Asking again before that time only repeats the answer, so after a 429 nothing is sent
/// until the time the server named or, when it named none, until a delay that doubles with
/// every 429 in a row. Right after an answer with data a repeated request is skipped as
/// well: the numbers cannot have moved, and a burst of clicks on Refresh is what trips the limit.
struct QuotaRequestGate {

    /// The earliest time of the next request after a 429. Nil while not rate limited.
    private(set) var blockedUntil: Date?

    /// How many 429s arrived in a row. Sets the delay when the server names none.
    private(set) var consecutiveRateLimits = 0

    private var lastSuccess: Date?

    func allowsRequest(at now: Date) -> Bool {
        if let blockedUntil {
            let remaining = blockedUntil.timeIntervalSince(now)
            // A wait longer than the longest one this gate sets means the clock was set
            // back: the block is not to be trusted any more.
            if remaining > 0 && remaining <= Constants.Refresh.maxBackoffSeconds { return false }
        }
        if let lastSuccess {
            let age = now.timeIntervalSince(lastSuccess)
            if age >= 0 && age < Constants.API.minimumSpacingSeconds { return false }
        }
        return true
    }

    mutating func recordSuccess(at now: Date) {
        blockedUntil = nil
        consecutiveRateLimits = 0
        lastSuccess = now
    }

    /// - Parameters:
    ///   - retryAfter: the wait the server asked for, if it named one.
    ///   - baseInterval: the usual time between two automatic refreshes.
    mutating func recordRateLimit(retryAfter: TimeInterval?, baseInterval: TimeInterval, at now: Date) {
        consecutiveRateLimits += 1
        let longest = Constants.Refresh.maxBackoffSeconds
        let wait: TimeInterval
        if let retryAfter {
            wait = min(max(retryAfter, Constants.Refresh.minRetrySeconds), longest)
        } else {
            wait = min(baseInterval * pow(2.0, Double(consecutiveRateLimits)), longest)
        }
        blockedUntil = now.addingTimeInterval(wait)
        lastSuccess = nil
    }

    /// Any other failure (offline, signed out) is no reason to wait: the next request may go at once.
    mutating func recordFailure() {
        blockedUntil = nil
        consecutiveRateLimits = 0
        lastSuccess = nil
    }
}
