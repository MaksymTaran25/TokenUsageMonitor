// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.
//
// Loads Claude Code OAuth credentials from the macOS Keychain or the
// fallback credentials file at ~/.claude/.credentials.json.
//
// DISCLAIMER: This uses credentials stored by Claude Code for the purpose
// of reading the user's own usage data. No credentials are transmitted
// to any third party. The token is used solely to call Anthropic's own
// usage endpoint on behalf of the authenticated user.
//
// Access is read-only. The app never refreshes, replaces or deletes the
// credentials; keeping them valid is left to Claude Code.

import Foundation
import OSLog

enum CredentialError: Error, LocalizedError {
    case notFound
    case malformed

    var errorDescription: String? {
        switch self {
        case .notFound:
            return "Claude Code credentials not found.\nRun claude in Terminal and sign in with /login."
        case .malformed:
            return "Could not read Claude Code credentials.\nTry /logout and /login in Claude Code."
        }
    }
}

final class OAuthManager {
    static let shared = OAuthManager()
    private init() {}

    /// The Keychain item Claude Code stores its credentials in.
    private let keychain = KeychainStore(service: "Claude Code-credentials")
    private let credentialsFile  = FileManager.default
        .homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/.credentials.json")

    // MARK: - Public

    func loadCredentials() throws -> OAuthCredentials {
        if let creds = keychain.read().flatMap(OAuthCredentials.init(credentialsJSON:)) {
            Logger.oauth.debug("Loaded credentials from keychain (expired: \(creds.isExpired))")
            return creds
        }
        if let creds = loadFromFile() {
            Logger.oauth.warning("Keychain empty - fell back to credentials file")
            return creds
        }
        Logger.oauth.error("No credentials found in keychain or file")
        throw CredentialError.notFound
    }

    // MARK: - File fallback

    private func loadFromFile() -> OAuthCredentials? {
        guard let raw = try? String(contentsOf: credentialsFile, encoding: .utf8) else { return nil }
        return OAuthCredentials(credentialsJSON: raw)
    }
}
