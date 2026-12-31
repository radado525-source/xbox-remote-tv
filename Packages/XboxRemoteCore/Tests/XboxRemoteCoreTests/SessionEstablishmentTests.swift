import Foundation
import XCTest
@testable import XboxRemoteCore

final class SessionEstablishmentTests: XCTestCase {
    func testCompleteRemotePlaySessionHandshakeSDPAndTeredoLANICEExchange() async throws {
        let mockHTTP = MockHTTPClient()

        // 1. POST /v5/sessions/home/play
        mockHTTP.enqueue(json: """
        {
          "sessionPath": "v5/sessions/home/8f12b4a0-9911-4abc-8822-112233445566",
          "state": "Provisioning"
        }
        """)

        // 2. GET /state #1 -> Provisioning
        mockHTTP.enqueue(json: """
        { "state": "Provisioning" }
        """)

        // 3. GET /state #2 -> ReadyToConnect (triggers POST /connect with MSAL transfer token)
        mockHTTP.enqueue(json: """
        { "state": "ReadyToConnect" }
        """)

        // 4. POST /connect -> 200 OK
        mockHTTP.enqueue(statusCode: 200, json: "")

        // 5. GET /state #3 -> Provisioned
        mockHTTP.enqueue(json: """
        { "state": "Provisioned" }
        """)

        // 6. POST /sdp -> 202 Accepted
        mockHTTP.enqueue(statusCode: 202, json: "")

        // 7. GET /sdp #1 -> 204 No Content (not ready yet)
        mockHTTP.enqueue(statusCode: 204, json: "")

        // 8. GET /sdp #2 -> 200 with nested exchangeResponse JSON string
        mockHTTP.enqueue(statusCode: 200, json: """
        {
          "exchangeResponse": "{\\"messageType\\":\\"answer\\",\\"sdp\\":\\"v=0\\\\r\\\\no=- 1 1 IN IP4 192.168.1.50\\\\r\\\\nm=audio 9 UDP/TLS/RTP/SAVPF 111\\\\r\\\\nm=video 9 UDP/TLS/RTP/SAVPF 102\\\\r\\\\n\\",\\"status\\":\\"success\\"}"
        }
        """)

        // 9. POST /ice -> 202 Accepted
        mockHTTP.enqueue(statusCode: 202, json: "")

        // 10. GET /ice -> returns both a Teredo IPv6 candidate, a LAN 192.168.1.50 host candidate, and end-of-candidates
        mockHTTP.enqueue(statusCode: 200, json: """
        {
          "exchangeResponse": "[{\\"candidate\\":\\"a=candidate:1 1 UDP 2130706431 2001::ce49:7601:e866:efff:62c3:fffe 9002 typ host\\",\\"sdpMLineIndex\\":\\"0\\",\\"sdpMid\\":\\"0\\"},{\\"candidate\\":\\"a=candidate:2 1 UDP 2130706000 192.168.1.50 9002 typ host\\",\\"sdpMLineIndex\\":\\"0\\",\\"sdpMid\\":\\"0\\"},{\\"candidate\\":\\"a=end-of-candidates\\",\\"sdpMLineIndex\\":\\"0\\",\\"sdpMid\\":\\"0\\"}]"
        }
        """)

        // 11. POST /keepalive & DELETE session
        mockHTTP.enqueue(statusCode: 200, json: "{}")
        mockHTTP.enqueue(statusCode: 200, json: "{}")

        let client = XboxSignalingClient(
            baseURL: URL(string: "https://weu.core.gssv-play-prod.xboxlive.com")!,
            gsToken: "gs-token-123",
            httpClient: mockHTTP,
            sleepClosure: { _ in }
        )

        let settings = StreamingQualitySettings(resolution: .p1080)
        let started = try await client.startHomeSession(consoleServerId: "FD00SERIES_S", settings: settings)
        XCTAssertEqual(started.resolvedSessionId, "8f12b4a0-9911-4abc-8822-112233445566")

        var observedStates: [StreamSessionStateType] = []
        let stateCollector = StateCollector()
        try await client.waitUntilProvisioned(
            sessionPath: started.sessionPath,
            transferTokenProvider: { "msal-lpt-transfer-999" },
            onStateChanged: { st in await stateCollector.append(st) }
        )
        observedStates = await stateCollector.states
        XCTAssertEqual(observedStates, [.provisioning, .readyToConnect, .provisioned])

        let sdpAnswer = try await client.exchangeSDP(
            sessionPath: started.sessionPath,
            offerSDP: "v=0\r\nm=video 9 UDP/TLS/RTP/SAVPF 102\r\n"
        )
        XCTAssertTrue(sdpAnswer.sdp.contains("192.168.1.50"))

        let remoteICE = try await client.exchangeICE(
            sessionPath: started.sessionPath,
            localCandidates: [
                SignalingICECandidate(
                    candidate: "a=candidate:1 1 UDP 2130706431 192.168.1.25 54321 typ host",
                    sdpMLineIndex: "0",
                    sdpMid: "0"
                )
            ]
        )

        // Expect: 1 LAN candidate (192.168.1.50 prioritized #1 with preferLan=true) +
        // 2 extracted Teredo IPv4 candidates (157.60.0.1:9002 and 157.60.0.1:4096) + 1 original Teredo IPv6 candidate = 4
        XCTAssertEqual(remoteICE.count, 4)
        XCTAssertEqual(remoteICE.first?.preferLan, true)
        XCTAssertTrue(remoteICE[0].candidate.contains("192.168.1.50 9002"))
        XCTAssertTrue(remoteICE.contains(where: { $0.candidate.contains("157.60.0.1 9002") }))
        XCTAssertTrue(remoteICE.contains(where: { $0.candidate.contains("157.60.0.1 4096") }))

        try await client.sendKeepalive(sessionPath: started.sessionPath)
        try await client.stopSession(sessionPath: started.sessionPath)
    }

    func testMessageAndControlChannelHandshakeSequence() throws {
        let handler = MessageChannelHandler(clientInstallId: "11111111-2222-3333-4444-555555555555", cvPrefix: "testcv")
        let handshakeJSON = handler.buildHandshakeJSON()
        XCTAssertTrue(handshakeJSON.contains("\"type\":\"Handshake\""))
        XCTAssertTrue(handshakeJSON.contains("\"version\":\"messageV1\""))

        let ackData = Data("""
        {"type":"HandshakeAck","version":"messageV1","id":"ack-1","cv":"testcv.1"}
        """.utf8)
        let event = handler.handleIncomingData(ackData, resolution: .p1080)

        guard case .handshakeAcknowledged(let outbound) = event else {
            return XCTFail("Expected handshakeAcknowledged event")
        }
        XCTAssertEqual(outbound.count, 6)
        XCTAssertTrue(outbound[0].contains("/streaming/systemUi/configuration"))
        XCTAssertTrue(outbound[5].contains("/streaming/characteristics/dimensionschanged"))
        XCTAssertTrue(outbound[5].contains("1920"))
        XCTAssertTrue(outbound[5].contains("1080"))

        // Verify touch layout transaction is cleanly cancelled on Apple TV (0 touch points)
        let touchTx = Data("""
        {"type":"TransactionStart","id":"tx-99","target":"/streaming/touchcontrols/showlayoutv2","content":"{}","cv":"srv.4"}
        """.utf8)
        if case .responseJSON(let cancelJSON) = handler.handleIncomingData(touchTx) {
            XCTAssertTrue(cancelJSON.contains("\"type\":\"ReceiverCancel\""))
            XCTAssertTrue(cancelJSON.contains("\"cv\":\"srv.5\""))
        } else {
            XCTFail("Expected ReceiverCancel for touchcontrols transaction on tvOS")
        }

        // Verify ControlChannel authorization & keyframe messages
        let authControl = ControlChannelProtocol.authorizationRequestJSON()
        XCTAssertTrue(authControl.contains("4BDB3609-C1F1-4195-9B37-FEFF45DA8B8E"))
        let keyframeReq = ControlChannelProtocol.videoKeyframeRequestJSON(ifrRequested: true)
        XCTAssertTrue(keyframeReq.contains("videoKeyframeRequested"))
    }
}

private actor StateCollector {
    private(set) var states: [StreamSessionStateType] = []
    func append(_ state: StreamSessionStateType) {
        states.append(state)
    }
}
