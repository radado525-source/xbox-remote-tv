import Foundation
import XCTest
@testable import XboxRemoteCore

final class ConsoleDiscoveryTests: XCTestCase {
    private func makeDummyCredentials() -> XboxSessionCredentials {
        XboxSessionCredentials(
            oauthTokens: StoredOAuthTokens(
                accessToken: "oa",
                refreshToken: "or",
                scope: "xboxlive.signin",
                expiresAt: Date().addingTimeInterval(3600)
            ),
            webToken: XboxLiveTokenResponse(
                issueInstant: "2026-12-31T00:00:00Z",
                notAfter: "2027-01-01T00:00:00Z",
                token: "web-xsts-token",
                displayClaims: .init(xui: [.init(uhs: "uhs999", xid: "253327489999", gtg: "LivingRoomGamer")])
            ),
            xHomeToken: StreamingTokenResponse(
                offeringSettings: .init(
                    allowRegionSelection: true,
                    regions: [
                        StreamingRegion(
                            name: "WestEurope",
                            baseUri: "https://weu.core.gssv-play-prod.xboxlive.com",
                            isDefault: true
                        )
                    ]
                ),
                market: "US",
                gsToken: "gs-home-token",
                tokenType: "Bearer",
                durationInSeconds: 3600
            )
        )
    }

    func testDiscoverXboxSeriesSViaGSSVServersEndpoint() async throws {
        let mockHTTP = MockHTTPClient()
        mockHTTP.enqueue(json: """
        {
          "totalItems": 1,
          "results": [
            {
              "deviceName": "Bedroom Series S",
              "serverId": "FD00112233445566",
              "powerState": "ConnectedStandby",
              "consoleType": "XboxSeriesS",
              "playPath": "v5/sessions/home/play",
              "outOfHomeWarning": false,
              "wirelessWarning": false,
              "isDevKit": false
            }
          ],
          "continuationToken": null
        }
        """)

        let service = XboxConsoleDiscoveryService(httpClient: mockHTTP, sleepClosure: { _ in })
        let consoles = try await service.discoverConsoles(credentials: makeDummyCredentials())

        XCTAssertEqual(consoles.count, 1)
        XCTAssertEqual(consoles[0].serverId, "FD00112233445566")
        XCTAssertEqual(consoles[0].deviceName, "Bedroom Series S")
        XCTAssertEqual(consoles[0].friendlyModelName, "Xbox Series S")
        XCTAssertEqual(consoles[0].powerState, .connectedStandby)
        XCTAssertFalse(consoles[0].powerState.isReadyToStream)
    }

    func testDiscoverConsolesFallsBackToXCCSDeviceListAndWakesConsole() async throws {
        let mockHTTP = MockHTTPClient()

        // 1. Primary GSSV returns empty list -> falls back to XCCS /lists/devices
        mockHTTP.enqueue(json: """
        { "totalItems": 0, "results": [] }
        """)
        mockHTTP.enqueue(json: """
        {
          "result": [
            {
              "id": "FD00AABBCCDDEEFF",
              "name": "Office Xbox Series S",
              "consoleType": "XboxSeriesS",
              "powerState": "ConnectedStandby"
            }
          ]
        }
        """)

        // 2. Wake command POST /commands
        mockHTTP.enqueue(json: """
        { "status": "Success" }
        """)

        // 3. Poll #1 still ConnectedStandby
        mockHTTP.enqueue(json: """
        {
          "totalItems": 1,
          "results": [
            {
              "deviceName": "Office Xbox Series S",
              "serverId": "FD00AABBCCDDEEFF",
              "powerState": "ConnectedStandby",
              "consoleType": "XboxSeriesS"
            }
          ]
        }
        """)

        // 4. Poll #2 transitions to On!
        mockHTTP.enqueue(json: """
        {
          "totalItems": 1,
          "results": [
            {
              "deviceName": "Office Xbox Series S",
              "serverId": "FD00AABBCCDDEEFF",
              "powerState": "On",
              "consoleType": "XboxSeriesS"
            }
          ]
        }
        """)

        let service = XboxConsoleDiscoveryService(httpClient: mockHTTP, sleepClosure: { _ in })
        let creds = makeDummyCredentials()

        let initial = try await service.discoverConsoles(credentials: creds)
        XCTAssertEqual(initial.first?.serverId, "FD00AABBCCDDEEFF")
        XCTAssertEqual(initial.first?.powerState, .connectedStandby)

        let woken = try await service.wakeAndWaitUntilReady(
            consoleId: "FD00AABBCCDDEEFF",
            credentials: creds,
            maxAttempts: 5,
            pollIntervalSeconds: 1
        )
        XCTAssertEqual(woken.powerState, .on)
        XCTAssertTrue(woken.powerState.isReadyToStream)

        // Verify XCCS WakeUp command payload
        let wakeRequest = try XCTUnwrap(mockHTTP.recordedRequests.first(where: {
            $0.url?.host == "xccs.xboxlive.com" && $0.url?.path == "/commands"
        }))
        XCTAssertEqual(wakeRequest.value(forHTTPHeaderField: "skillplatform"), "RemoteManagement")
        let bodyStr = String(data: wakeRequest.httpBody ?? Data(), encoding: .utf8) ?? ""
        XCTAssertTrue(bodyStr.contains("\"command\":\"WakeUp\""))
        XCTAssertTrue(bodyStr.contains("\"linkedXboxId\":\"FD00AABBCCDDEEFF\""))
    }

    func testFetchProfileAndRecentTitles() async throws {
        let mockHTTP = MockHTTPClient()
        mockHTTP.enqueue(json: """
        {
          "profileUsers": [
            {
              "id": "253327489999",
              "settings": [
                { "id": "Gamertag", "value": "SeriesSPro" },
                { "id": "GameDisplayName", "value": "SeriesSPro" },
                { "id": "Gamerscore", "value": "48250" }
              ]
            }
          ]
        }
        """)
        mockHTTP.enqueue(json: """
        {
          "titles": [
            {
              "titleId": "1717113201",
              "name": "Forza Horizon 5",
              "displayImage": "https://images-eds-ssl.xboxlive.com/image?url=fh5",
              "achievement": { "currentGamerscore": 850, "totalGamerscore": 1000 },
              "titleHistory": { "lastTimePlayed": "2026-12-30T21:15:00.000Z" }
            }
          ]
        }
        """)

        let service = XboxConsoleDiscoveryService(httpClient: mockHTTP)
        let creds = makeDummyCredentials()

        let profile = try await service.fetchUserProfile(webToken: creds.webToken)
        XCTAssertEqual(profile.gamertag, "SeriesSPro")
        XCTAssertEqual(profile.gamerscore, "48250")

        let titles = try await service.fetchRecentTitles(webToken: creds.webToken, xuid: profile.xuid)
        XCTAssertEqual(titles.count, 1)
        XCTAssertEqual(titles[0].name, "Forza Horizon 5")
        XCTAssertEqual(titles[0].currentGamerscore, 850)
    }
}
