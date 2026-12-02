// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import Foundation

/// The part of Claude Code's sign-in this app uses: the access token and when it expires.
struct OAuthCredentials: Equatable {
    let accessToken: String
    let expiresAt: Date?

    /// True once the token is within the expiry buffer of its deadline.
    /// Tokens with no recorded expiry are assumed to be valid.
    func isExpired(at now: Date = Date()) -> Bool {
        guard let expiresAt else { return false }
        return now >= expiresAt.addingTimeInterval(-Constants.OAuth.expiryBufferSeconds)
    }

    var isExpired: Bool { isExpired() }
}

extension OAuthCredentials {
    /// Reads credentials from the JSON document Claude Code keeps in its Keychain item
    /// (and in ~/.claude/.credentials.json where there is no Keychain):
    ///
    ///     {"claudeAiOauth": {"accessToken": "...", "expiresAt": 1775131200000, ...}, ...}
    ///
    /// The flat form (`{"accessToken": ...}` at the top level) is accepted as well.
    /// Nothing else in the document is read; the refresh token in particular is left alone.
    init?(credentialsJSON json: String) {
        guard let root = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
        else { return nil }
        let oauth = root["claudeAiOauth"] as? [String: Any] ?? root

        guard let accessToken = oauth["accessToken"] as? String, !accessToken.isEmpty else { return nil }

        self.accessToken = accessToken
        self.expiresAt   = (oauth["expiresAt"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
    }
}
