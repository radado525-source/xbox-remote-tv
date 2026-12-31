import Foundation
import XCTest
@testable import XboxRemoteCore

final class AuthenticationTests: XCTestCase {
    func testDeviceCodeRequestAndPollingHandlesPendingSlowDownAndSuccess() async throws {
        let mockHTTP = MockHTTPClient()
        let tokenStore = InMemoryTokenStore()
        let sleepRecorder = SleepRecorder()

        // 1. Device code response
        mockHTTP.enqueue(json: """
        {
          "user_code": "ABCD-EFGH",
          "device_code": "dev-code-123",
          "verification_uri": "https://www.microsoft.com/link",
          "expires_in": 900,
          "interval": 2,
          "message": "Open microsoft.com/link and enter ABCD-EFGH"
        }
        """)

        // 2. Poll #1 -> authorization_pending
        mockHTTP.enqueue(statusCode: 400, json: """
        {"error": "authorization_pending", "error_description": "User has not completed auth yet"}
        """)

        // 3. Poll #2 -> slow_down (must add +5s to interval)
        mockHTTP.enqueue(statusCode: 400, json: """
        {"error": "slow_down"}
        """)

        // 4. Poll #3 -> approved OAuth tokens
        mockHTTP.enqueue(statusCode: 200, json: """
        {
          "token_type": "Bearer",
          "scope": "xboxlive.signin openid profile offline_access",
          "expires_in": 3600,
          "access_token": "ms-oauth-access-token",
          "refresh_token": "ms-oauth-refresh-token"
        }
        """)

        let auth = MicrosoftDeviceAuthenticator(
            httpClient: mockHTTP,
            tokenStore: tokenStore,
            sleepClosure: { ns in await sleepRecorder.record(ns) }
        )

        let code = try await auth.requestDeviceCode()
        XCTAssertEqual(code.userCode, "ABCD-EFGH")
        XCTAssertEqual(code.verificationURI, "https://www.microsoft.com/link")

        let stored = try await auth.pollForOAuthTokens(deviceCode: code)
        XCTAssertEqual(stored.accessToken, "ms-oauth-access-token")
        XCTAssertEqual(stored.refreshToken, "ms-oauth-refresh-token")
        XCTAssertFalse(stored.isExpired())
        XCTAssertEqual(try tokenStore.loadOAuthTokens(), stored)

        // Verify RFC 8628 slow_down backoff increased poll delay from 2s -> 2s -> 7s
        let sleeps = await sleepRecorder.valuesSeconds
        XCTAssertEqual(sleeps, [2, 2, 7])
    }

    func testFullSessionCredentialChainRefreshesExpiredTokenAndResolvesXHomeAndTransferToken() async throws {
        let mockHTTP = MockHTTPClient()
        let expired = StoredOAuthTokens(
            accessToken: "expired-access",
            refreshToken: "valid-refresh-token",
            scope: MicrosoftDeviceAuthenticator.defaultScope,
            expiresAt: Date().addingTimeInterval(-120)
        )
        let store = InMemoryTokenStore(initial: expired)

        mockHTTP.setFallback { req in
            let url = req.url!.absoluteString
            let makeResp: (Int, String) -> (Data, HTTPURLResponse) = { code, body in
                (Data(body.utf8), HTTPURLResponse(url: req.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
            }

            if url.contains("login.microsoftonline.com/consumers/oauth2/v2.0/token") {
                return makeResp(200, """
                {
                  "token_type": "Bearer",
                  "scope": "xboxlive.signin openid profile offline_access",
                  "expires_in": 3600,
                  "access_token": "fresh-access-token",
                  "refresh_token": "fresh-refresh-token"
                }
                """)
            }
            if url.contains("user.auth.xboxlive.com/user/authenticate") {
                let bodyText = String(data: req.httpBody ?? Data(), encoding: .utf8) ?? ""
                XCTAssertTrue(bodyText.contains("d=fresh-access-token"))
                return makeResp(200, """
                {
                  "IssueInstant": "2026-12-31T00:00:00Z",
                  "NotAfter": "2027-01-01T00:00:00Z",
                  "Token": "xbl-user-jwt",
                  "DisplayClaims": { "xui": [{ "uhs": "uhs-12345" }] }
                }
                """)
            }
            if url.contains("xsts.auth.xboxlive.com/xsts/authorize") {
                let bodyText = String(data: req.httpBody ?? Data(), encoding: .utf8) ?? ""
                if bodyText.contains("http:\\/\\/gssv.xboxlive.com\\/") || bodyText.contains("http://gssv.xboxlive.com/") {
                    return makeResp(200, """
                    {
                      "IssueInstant": "2026-12-31T00:00:00Z",
                      "NotAfter": "2027-01-01T00:00:00Z",
                      "Token": "gssv-xsts-jwt",
                      "DisplayClaims": { "xui": [{ "uhs": "uhs-12345" }] }
                    }
                    """)
                }
                return makeResp(200, """
                {
                  "IssueInstant": "2026-12-31T00:00:00Z",
                  "NotAfter": "2027-01-01T00:00:00Z",
                  "Token": "web-xsts-jwt",
                  "DisplayClaims": { "xui": [{ "uhs": "uhs-12345", "xid": "2533274800000001", "gtg": "SeriesSPlayer" }] }
                }
                """)
            }
            if url.contains("xhome.gssv-play-prod.xboxlive.com/v2/login/user") {
                return makeResp(200, """
                {
                  "offeringSettings": {
                    "allowRegionSelection": true,
                    "regions": [
                      {
                        "name": "WestEurope",
                        "baseUri": "https://weu.core.gssv-play-prod.xboxlive.com",
                        "networkTestHostname": "weu.core.gssv-play-prod.xboxlive.com",
                        "isDefault": true,
                        "fallbackPriority": 0
                      }
                    ]
                  },
                  "market": "CZ",
                  "gsToken": "xhome-gs-streaming-token",
                  "tokenType": "Bearer",
                  "durationInSeconds": 14400
                }
                """)
            }
            if url.contains("login.live.com/oauth20_token.srf") {
                return makeResp(200, """
                {
                  "token_type": "Bearer",
                  "scope": "PURPOSE_XBOX_CLOUD_CONSOLE_TRANSFER_TOKEN",
                  "expires_in": 3600,
                  "access_token": "lpt-console-transfer-token",
                  "refresh_token": "fresh-refresh-token"
                }
                """)
            }

            return makeResp(404, "{}")
        }

        let auth = MicrosoftDeviceAuthenticator(httpClient: mockHTTP, tokenStore: store)
        let restored = try await auth.restoreSession()
        let creds = try XCTUnwrap(restored)

        XCTAssertEqual(creds.oauthTokens.accessToken, "fresh-access-token")
        XCTAssertEqual(creds.webToken.authorizationHeaderValue, "XBL3.0 x=uhs-12345;web-xsts-jwt")
        XCTAssertEqual(creds.webToken.gamertag, "SeriesSPlayer")
        XCTAssertEqual(creds.xHomeToken.gsToken, "xhome-gs-streaming-token")
        XCTAssertEqual(creds.xHomeToken.defaultRegion?.name, "WestEurope")

        let transferToken = try await auth.fetchConsoleTransferToken()
        XCTAssertEqual(transferToken, "lpt-console-transfer-token")

        try await auth.logout()
        XCTAssertNil(try store.loadOAuthTokens())
    }

    func testXSTSAccountMissingErrorMapsCleanly() async throws {
        let mockHTTP = MockHTTPClient()
        mockHTTP.enqueue(statusCode: 401, json: """
        { "Identity": "0", "XErr": 2148916233, "Message": "Account has no Xbox profile" }
        """)

        let auth = MicrosoftDeviceAuthenticator(httpClient: mockHTTP, tokenStore: InMemoryTokenStore())
        do {
            _ = try await auth.authorizeXSTS(xboxUserToken: "user-jwt", relyingParty: "http://xboxlive.com")
            XCTFail("Expected xstsAccountMissing error")
        } catch let error as XboxAuthError {
            XCTAssertEqual(error, .xstsAccountMissing)
        }
    }

    #if canImport(Security)
    func testKeychainTokenStoreRoundTripAndClear() throws {
        let testService = "com.xboxremotetv.tests.\(UUID().uuidString)"
        let keychain = KeychainTokenStore(service: testService, account: "unit-test-account")
        defer { try? keychain.clearAll() }

        XCTAssertNil(try keychain.loadOAuthTokens())

        let initial = StoredOAuthTokens(
            accessToken: "secret-access-1",
            refreshToken: "secret-refresh-1",
            scope: "xboxlive.signin",
            expiresAt: Date(timeIntervalSince1970: 1_900_000_000)
        )
        try keychain.saveOAuthTokens(initial)
        XCTAssertEqual(try keychain.loadOAuthTokens(), initial)

        let updated = StoredOAuthTokens(
            accessToken: "secret-access-2",
            refreshToken: "secret-refresh-2",
            scope: "xboxlive.signin",
            expiresAt: Date(timeIntervalSince1970: 1_900_003_600)
        )
        try keychain.saveOAuthTokens(updated)
        XCTAssertEqual(try keychain.loadOAuthTokens(), updated)

        try keychain.clearAll()
        XCTAssertNil(try keychain.loadOAuthTokens())
    }
    #endif
}

private actor SleepRecorder {
    private(set) var valuesSeconds: [UInt64] = []

    func record(_ nanoseconds: UInt64) {
        valuesSeconds.append(nanoseconds / 1_000_000_000)
    }
}
