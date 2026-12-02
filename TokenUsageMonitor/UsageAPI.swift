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
    case rateLimited
    case httpError(Int)
    case noData
    case parseError

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "Token expired. Run claude in Terminal to refresh your session."
        case .rateLimited:
            return nil // handled gracefully in UI as 100% usage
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
        case 429:       throw UsageAPIError.rateLimited
        default:        throw UsageAPIError.httpError(http.statusCode)
        }

        return try parseBuckets(data)
    }

    // MARK: - Response parsing

    /// Decodes the usage response into quota buckets, shortest window first.
    ///
    /// The endpoint is undocumented and its shape has changed before, so this accepts
    /// either an object keyed by bucket name or an array of named buckets, and skips
    /// members that are not buckets (for example `null` placeholders).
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
            Logger.data.warning("Bucket '\(name)' has no recognized utilization field. Keys: \(Array(d.keys))")
            return nil
        }

        // Try multiple reset field names and formats
        var resetsAt: Date?
        if let str = d["resets_at"] as? String {
            resetsAt = parseISO8601(str)
        } else if let epoch = d["resets_at"] as? Double {
            // Unix timestamp (seconds or milliseconds)
            resetsAt = epoch > 1e12 ? Date(timeIntervalSince1970: epoch / 1000) : Date(timeIntervalSince1970: epoch)
        }

        return QuotaBucket(name: name, utilization: utilization, resetsAt: resetsAt)
    }
}
