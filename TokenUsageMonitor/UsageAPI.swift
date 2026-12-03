// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.
//
// Fetches quota utilization from Anthropic's OAuth usage endpoint.
//
// Endpoint: GET https://api.anthropic.com/api/oauth/usage
// This endpoint is not publicly documented by Anthropic. It is the same
// endpoint used by the Claude.ai web dashboard to display usage limits.
//
// DISCLAIMER: This is an unofficial integration. Use at your own risk.
// This app is not affiliated with or endorsed by Anthropic.

import Foundation
import OSLog

enum UsageAPIError: Error, LocalizedError {
    case unauthorized
    /// HTTP 429, with the wait from its `Retry-After` header when it had one.
    case rateLimited(retryAfter: TimeInterval?)
    case httpError(Int)
    case noData
    case parseError

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "Token expired. Run claude in Terminal to refresh your session."
        case .rateLimited:
            return nil // shown as a banner above the last known limits
        case .httpError(let code):
            return "Server returned HTTP \(code)."
        case .noData:
            return "No usage data returned."
        case .parseError:
            return "Could not parse usage response."
        }
    }
}

struct UsageAPI {
    private static let url = URL(string: "https://api.anthropic.com/api/oauth/usage")!

    /// Identifies this app and its version, so the requests are attributable.
    static let userAgent: String = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        return "TokenUsageMonitor/\(version) (+https://github.com/MaksymTaran25/TokenUsageMonitor)"
    }()

    static func fetchBuckets(accessToken: String) async throws -> [QuotaBucket] {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20",       forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json",        forHTTPHeaderField: "Content-Type")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = Constants.API.timeoutSeconds

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse else { throw UsageAPIError.parseError }

        switch http.statusCode {
        case 200:       break
        case 401, 403:  throw UsageAPIError.unauthorized
        case 429:
            throw UsageAPIError.rateLimited(
                retryAfter: retryAfter(from: http.value(forHTTPHeaderField: "Retry-After")))
        default:        throw UsageAPIError.httpError(http.statusCode)
        }

        return try parseBuckets(data)
    }

    /// The wait a `Retry-After` header asks for: a number of seconds, or an HTTP date.
    /// Nil when the header is missing or says neither.
    static func retryAfter(from value: String?, now: Date = Date()) -> TimeInterval? {
        guard let value = value?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
        if let seconds = TimeInterval(value) {
            return seconds.isFinite && seconds >= 0 ? seconds : nil
        }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "GMT")
        format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        guard let date = format.date(from: value) else { return nil }
        return max(0, date.timeIntervalSince(now))
    }

    // MARK: - Response parsing

    /// Decodes the usage response into quota buckets, shortest window first.
    ///
    /// The endpoint is undocumented and its shape has changed before, so this accepts
    /// either an object keyed by bucket name or an array of named buckets, and skips
    /// members that are not buckets (for example `null` placeholders).
    ///
    /// Newer responses also carry a `limits` array. It is the only place a weekly limit
    /// for a single model appears, so those are read from it; the session and all-models
    /// limits are taken from it too when their own keys are missing.
    static func parseBuckets(_ data: Data) throws -> [QuotaBucket] {
        if let raw = String(data: data, encoding: .utf8) {
            Logger.data.debug("API raw response: \(raw.prefix(1000))")
        }

        guard let obj = try? JSONSerialization.jsonObject(with: data) else {
            throw UsageAPIError.parseError
        }

        var buckets: [QuotaBucket] = []

        if let dict = obj as? [String: Any] {
            for (key, value) in dict {
                if let d = value as? [String: Any], let b = makeBucket(name: key, d: d) {
                    buckets.append(b)
                }
            }
            for b in limitBuckets(dict["limits"]) where !buckets.contains(where: { $0.name == b.name }) {
                buckets.append(b)
            }
        } else if let array = obj as? [[String: Any]] {
            for item in array {
                let name = item["type"] as? String ?? item["name"] as? String ?? "limit"
                if let b = makeBucket(name: name, d: item) {
                    buckets.append(b)
                }
            }
        }

        if buckets.isEmpty { throw UsageAPIError.noData }

        for b in buckets {
            Logger.data.debug("API bucket: '\(b.name)' = \(b.utilization)% resets=\(b.resetsAt?.description ?? "nil")")
        }

        return sortedBuckets(buckets)
    }

    private static func makeBucket(name: String, d: [String: Any]) -> QuotaBucket? {
        // Try multiple field names: API has used "utilization", "used_percentage", "percent_used"
        let utilization: Double
        if let v = d["utilization"] as? Double           { utilization = v }
        else if let v = d["utilization"] as? Int         { utilization = Double(v) }
        else if let v = d["used_percentage"] as? Double  { utilization = v }
        else if let v = d["used_percentage"] as? Int     { utilization = Double(v) }
        else if let v = d["percent_used"] as? Double     { utilization = v }
        else {
            // Expected for members that are not limits, such as "extra_usage" when it is off.
            Logger.data.debug("Member '\(name)' has no recognized utilization field. Keys: \(Array(d.keys))")
            return nil
        }

        return QuotaBucket(name: name, utilization: utilization, resetsAt: resetDate(d["resets_at"]))
    }

    /// Buckets from the `limits` array. An entry looks like
    ///
    ///     {"kind": "weekly_scoped", "percent": 26, "resets_at": "2026-12-05T02:00:00Z",
    ///      "scope": {"model": {"display_name": "Fable"}}}
    ///
    /// and is given the name its keyed counterpart has, or would have: "five_hour",
    /// "seven_day", "seven_day_fable". Kinds without such a name are skipped.
    private static func limitBuckets(_ value: Any?) -> [QuotaBucket] {
        guard let limits = value as? [[String: Any]] else { return [] }
        return limits.compactMap { limit in
            guard let kind = limit["kind"] as? String,
                  let percent = limit["percent"] as? Double ?? (limit["percent"] as? Int).map(Double.init)
            else { return nil }

            let name: String
            switch kind {
            case "session":    name = "five_hour"
            case "weekly_all": name = "seven_day"
            case "weekly_scoped":
                let scope = limit["scope"] as? [String: Any]
                guard let model = (scope?["model"] as? [String: Any])?["display_name"] as? String else { return nil }
                // "Fable" becomes "fable", so the name has the shape of the keyed ones.
                let suffix = model.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: "_")
                guard !suffix.isEmpty else { return nil }
                name = QuotaBucket.scopedWeeklyPrefix + suffix
            default:
                return nil
            }
            return QuotaBucket(name: name, utilization: percent, resetsAt: resetDate(limit["resets_at"]))
        }
    }

    /// A reset time, given as an ISO 8601 string or as a Unix timestamp in seconds or milliseconds.
    private static func resetDate(_ value: Any?) -> Date? {
        if let string = value as? String { return parseISO8601(string) }
        if let epoch = value as? Double {
            return Date(timeIntervalSince1970: epoch > 1e12 ? epoch / 1000 : epoch)
        }
        return nil
    }
}
