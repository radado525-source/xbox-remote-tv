import Foundation
import XCTest
@testable import XboxRemoteCore

final class ReconnectionAndDiagnosticsTests: XCTestCase {
    func testTwoTierReconnectionPolicyEscalatesFromGracePeriodToICERestartToFullReconnect() {
        let policy = ReconnectionPolicy(
            maxICERestartAttempts: 2,
            maxFullReconnectAttempts: 3,
            baseBackoffSeconds: 1.5,
            maxBackoffSeconds: 10.0,
            transientDisconnectGraceSeconds: 3.0
        )

        // 1. Transient disconnect gets grace period first
        let step0 = policy.nextAction(
            isTransientDisconnect: true,
            iceRestartCount: 0,
            fullReconnectCount: 0,
            autoReconnectEnabled: true
        )
        XCTAssertEqual(step0, .waitGracePeriod(seconds: 3.0))

        // 2. Escalates to ICE restart attempts 1 and 2
        let ice1 = policy.nextAction(
            isTransientDisconnect: false,
            iceRestartCount: 0,
            fullReconnectCount: 0,
            autoReconnectEnabled: true
        )
        XCTAssertEqual(ice1, .attemptICERestart(attempt: 1, delaySeconds: 1.5))

        let ice2 = policy.nextAction(
            isTransientDisconnect: false,
            iceRestartCount: 1,
            fullReconnectCount: 0,
            autoReconnectEnabled: true
        )
        XCTAssertEqual(ice2, .attemptICERestart(attempt: 2, delaySeconds: 3.0))

        // 3. Escalates to full session re-provisioning with capped exponential backoff
        let full1 = policy.nextAction(
            isTransientDisconnect: false,
            iceRestartCount: 2,
            fullReconnectCount: 0,
            autoReconnectEnabled: true
        )
        XCTAssertEqual(full1, .attemptFullSessionReconnect(attempt: 1, delaySeconds: 1.5))

        let full3 = policy.nextAction(
            isTransientDisconnect: false,
            iceRestartCount: 2,
            fullReconnectCount: 2,
            autoReconnectEnabled: true
        )
        XCTAssertEqual(full3, .attemptFullSessionReconnect(attempt: 3, delaySeconds: 6.0))

        // 4. Exhausted attempts -> giveUp
        let exhausted = policy.nextAction(
            isTransientDisconnect: false,
            iceRestartCount: 2,
            fullReconnectCount: 3,
            autoReconnectEnabled: true
        )
        if case .giveUp = exhausted {
            // Expected
        } else {
            XCTFail("Expected giveUp once all recovery tiers are exhausted")
        }

        // 5. Disabled auto-reconnect gives up immediately
        let disabled = policy.nextAction(
            isTransientDisconnect: true,
            iceRestartCount: 0,
            fullReconnectCount: 0,
            autoReconnectEnabled: false
        )
        if case .giveUp = disabled {
            // Expected
        } else {
            XCTFail("Expected immediate giveUp when autoReconnectEnabled is false")
        }
    }

    func testBitrateAdaptationEngineReducesOnLossAndRecoversOnCleanLink() {
        let engine = BitrateAdaptationEngine(minBitrateKbps: 4_000, maxBitrateKbps: 18_000)

        // Heavy packet loss spike -> 20% bitrate drop + immediate keyframe request
        let congestedStats = StreamStatisticsSnapshot(
            roundTripTimeMs: 95,
            jitterMs: 32,
            packetsLost: 45,
            packetsReceived: 955
        )
        let (reduced, requestIDR) = engine.evaluate(
            currentTargetKbps: 15_000,
            stats: congestedStats,
            previousPacketsLost: 10
        )
        XCTAssertEqual(reduced, 12_000)
        XCTAssertTrue(requestIDR)

        // Clean low-latency LAN link -> steps back up by +1,000 kbps without unnecessary IDR spam
        let cleanStats = StreamStatisticsSnapshot(
            roundTripTimeMs: 4,
            jitterMs: 1.5,
            packetsLost: 45,
            packetsReceived: 2_500
        )
        let (recovered, requestIDRClean) = engine.evaluate(
            currentTargetKbps: reduced,
            stats: cleanStats,
            previousPacketsLost: 45
        )
        XCTAssertEqual(recovered, 13_000)
        XCTAssertFalse(requestIDRClean)
    }

    func testNetworkDiagnosticsProbesXboxEndpoints() async {
        let mockHTTP = MockHTTPClient { req in
            let resp = HTTPURLResponse(
                url: req.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: nil
            )!
            return (Data(), resp)
        }

        let service = NetworkDiagnosticsService(httpClient: mockHTTP)
        let results = await service.runDiagnostics(
            regionalGatewayURL: URL(string: "https://weu.core.gssv-play-prod.xboxlive.com")!
        )
        XCTAssertEqual(results.count, 5)
        XCTAssertTrue(results.allSatisfy(\.reachable))
    }
}
