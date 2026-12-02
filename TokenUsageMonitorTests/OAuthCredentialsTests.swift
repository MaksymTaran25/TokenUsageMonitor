// Token Usage Monitor
// An unofficial, open-source tool for monitoring Claude usage.
// Not affiliated with or endorsed by Anthropic. Use at your own risk.

import XCTest

final class OAuthCredentialsTests: XCTestCase {

    private let expiry = Date(timeIntervalSince1970: 1_775_131_200)

    // MARK: - Reading Claude Code's document

    func testInit_wrappedDocument() {
        let creds = OAuthCredentials(credentialsJSON: """
        {"claudeAiOauth": {"accessToken": "at", "refreshToken": "rt",
                           "expiresAt": 1775131200000, "scopes": ["user:profile"]},
         "somethingElse": {"ignored": true}}
        """)
        XCTAssertEqual(creds, OAuthCredentials(accessToken: "at", expiresAt: expiry))
    }

    func testInit_flatDocument() {
        let creds = OAuthCredentials(credentialsJSON: #"{"accessToken": "at"}"#)
        XCTAssertEqual(creds?.accessToken, "at")
        XCTAssertNil(creds?.expiresAt)
    }

    func testInit_missingOrEmptyAccessToken_fails() {
        XCTAssertNil(OAuthCredentials(credentialsJSON: #"{"claudeAiOauth": {"refreshToken": "rt"}}"#))
        XCTAssertNil(OAuthCredentials(credentialsJSON: #"{"claudeAiOauth": {"accessToken": ""}}"#))
        XCTAssertNil(OAuthCredentials(credentialsJSON: "not json"))
        XCTAssertNil(OAuthCredentials(credentialsJSON: "[]"))
        XCTAssertNil(OAuthCredentials(credentialsJSON: ""))
    }

    // MARK: - Keychain output decoding

    func testKeychainDecode_plainASCII_returnedAsIs() {
        XCTAssertEqual(KeychainStore.decode(securityOutput: "{\"a\":1}\n"), "{\"a\":1}")
    }

    func testKeychainDecode_hexEncodedUnicode_decoded() {
        // `security -w` hex-encodes any secret containing non-ASCII bytes.
        let document = #"{"displayName":"Zoë"}"#
        let hex = document.utf8.map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(KeychainStore.decode(securityOutput: hex + "\n"), document)
    }

    func testKeychainDecode_hexLookingSecrets_leftAlone() {
        // "4142" is printable text ("AB") in hex, which the tool would have printed verbatim.
        XCTAssertEqual(KeychainStore.decode(securityOutput: "4142"), "4142")
        // Not valid UTF-8 once decoded, so it was never encoded text.
        XCTAssertEqual(KeychainStore.decode(securityOutput: "deadbeef"), "deadbeef")
        XCTAssertEqual(KeychainStore.decode(securityOutput: "abc"), "abc")
    }

    // MARK: - Expiry

    func testIsExpired_appliesSafetyBuffer() {
        let creds = OAuthCredentials(accessToken: "at", expiresAt: expiry)
        XCTAssertFalse(creds.isExpired(at: expiry.addingTimeInterval(-61)))
        XCTAssertTrue(creds.isExpired(at: expiry.addingTimeInterval(-59)))
        XCTAssertTrue(creds.isExpired(at: expiry.addingTimeInterval(10)))
    }

    func testIsExpired_withoutExpiry_isNeverExpired() {
        let creds = OAuthCredentials(accessToken: "at", expiresAt: nil)
        XCTAssertFalse(creds.isExpired(at: .distantFuture))
    }
}
