import Foundation
import XCTest
@testable import XboxRemoteCore

final class ControllerInputTests: XCTestCase {
    func testClientMetadataAndGamepadBinaryWireFormatMatchGoldenVectors() {
        // Golden vector 1: ClientMetadata(seq=0, ts=1234.5, maxTouchPoints=0)
        let clientMeta = InputPacketEncoder.encodeClientMetadata(
            sequenceNumber: 0,
            timestampMs: 1234.5,
            maxTouchPoints: 0
        )
        XCTAssertEqual(clientMeta.count, 15)
        XCTAssertEqual(hexString(clientMeta), "08000000000000000000004a934000")

        // Golden vector 2: Gamepad packet (seq=42, ts=2500.0, Nexus|A|DPadUp|RightShoulder,
        // lx=+0.5, ly=-1.0 [Stick Down -> -32767], rx=-0.5, ry=+1.0 [Stick Up -> +32767], lt=0.5, rt=1.0)
        let state = GamepadInputState(
            gamepadIndex: 0,
            buttons: [.nexus, .a, .dpadUp, .rightShoulder],
            leftThumbX: 0.5,
            leftThumbY: -1.0,
            rightThumbX: -0.5,
            rightThumbY: 1.0,
            leftTrigger: 0.5,
            rightTrigger: 1.0
        )

        let packet = InputPacketEncoder.encodeDataPacket(
            sequenceNumber: 42,
            timestampMs: 2500.0,
            metadataFrames: [],
            gamepadFrames: [state]
        )
        XCTAssertEqual(packet.count, 38)
        XCTAssertEqual(
            hexString(packet),
            "02002a000000000000000088a34001001221ff3f018001c0ff7fff7fffff01163f0000000000"
        )
    }

    func testControllerMapperMapsAllXboxButtonsAnalogAxesDeadzoneAndViewMenuChords() {
        let mapper = ControllerInputMapper()
        mapper.overlayHoldDurationSeconds = 0.9

        // 1. Sub-deadzone stick drift (0.03, -0.04) is zeroed cleanly while active buttons map accurately
        let driftRaw = RawGamepadSnapshot(
            a: true,
            b: true,
            x: true,
            y: true,
            dpadUp: true,
            dpadDown: false,
            dpadLeft: true,
            dpadRight: false,
            leftShoulder: true,
            rightShoulder: true,
            leftThumbClick: true,
            rightThumbClick: true,
            menu: false,
            view: false,
            guide: false,
            leftThumbX: 0.03,
            leftThumbY: -0.04,
            rightThumbX: 0.85,
            rightThumbY: -0.50,
            leftTrigger: 0.75,
            rightTrigger: 1.0
        )

        let (mapped, action1) = mapper.mapSnapshot(driftRaw, deadzone: 0.08, timestampSeconds: 10.0)
        XCTAssertEqual(action1, .none)
        XCTAssertEqual(mapped.leftThumbX, 0)
        XCTAssertEqual(mapped.leftThumbY, 0)
        XCTAssertGreaterThan(mapped.rightThumbX, 0.75)
        XCTAssertLessThan(mapped.rightThumbY, -0.40)
        XCTAssertEqual(mapped.leftTrigger, 0.75, accuracy: 0.001)
        XCTAssertEqual(mapped.rightTrigger, 1.0, accuracy: 0.001)
        XCTAssertTrue(mapped.buttons.contains([.a, .b, .x, .y, .dpadUp, .dpadLeft, .leftShoulder, .rightShoulder, .leftThumb, .rightThumb]))

        // 2. Short tap of View + Menu (< 0.9s) triggers synthetic Nexus (Xbox Guide) pulse on release
        let chordDown = RawGamepadSnapshot(menu: true, view: true)
        let (duringChord, action2) = mapper.mapSnapshot(chordDown, timestampSeconds: 20.0)
        XCTAssertEqual(action2, .none)
        XCTAssertFalse(duringChord.buttons.contains(.menu))
        XCTAssertFalse(duringChord.buttons.contains(.view))

        let (afterShortRelease, action3) = mapper.mapSnapshot(RawGamepadSnapshot(), timestampSeconds: 20.3)
        XCTAssertEqual(action3, .none)
        XCTAssertTrue(afterShortRelease.buttons.contains(.nexus))

        // 3. Long hold of View + Menu (>= 0.9s) triggers in-stream HUD overlay
        let freshMapper = ControllerInputMapper()
        freshMapper.overlayHoldDurationSeconds = 0.9
        _ = freshMapper.mapSnapshot(chordDown, timestampSeconds: 100.0)
        let (_, holdAction) = freshMapper.mapSnapshot(chordDown, timestampSeconds: 101.0)
        XCTAssertEqual(holdAction, .toggleStreamOverlay)
    }

    func testDecodeIncomingVibrationAndServerDimensionsReports() {
        // Vibration report: type=128 (0x80 0x00), rumbleType=0, gamepadIndex=0,
        // left=80%, right=40%, leftTrig=25%, rightTrig=50%, duration=300ms (0x2C 0x01), delay=10ms (0x0A 0x00), repeat=2
        let vibBytes = Data([0x80, 0x00, 0x00, 0x00, 80, 40, 25, 50, 0x2C, 0x01, 0x0A, 0x00, 0x02])
        let decodedVib = InputPacketEncoder.decodeIncomingReport(vibBytes)
        guard case .vibration(let rumble) = decodedVib else {
            return XCTFail("Expected vibration report")
        }
        XCTAssertEqual(rumble.gamepadIndex, 0)
        XCTAssertEqual(rumble.leftMotorPercent, 0.80, accuracy: 0.001)
        XCTAssertEqual(rumble.rightMotorPercent, 0.40, accuracy: 0.001)
        XCTAssertEqual(rumble.leftTriggerMotorPercent, 0.25, accuracy: 0.001)
        XCTAssertEqual(rumble.rightTriggerMotorPercent, 0.50, accuracy: 0.001)
        XCTAssertEqual(rumble.durationMs, 300)
        XCTAssertEqual(rumble.delayMs, 10)
        XCTAssertEqual(rumble.repeatCount, 2)

        // ServerMetadata report: type=16 (0x10 0x00), height=1080 (0x38 0x04 0x00 0x00), width=1920 (0x80 0x07 0x00 0x00)
        let dimBytes = Data([0x10, 0x00, 0x38, 0x04, 0x00, 0x00, 0x80, 0x07, 0x00, 0x00])
        let decodedDims = InputPacketEncoder.decodeIncomingReport(dimBytes)
        XCTAssertEqual(decodedDims, .serverMetadata(ServerVideoDimensionsReport(width: 1920, height: 1080)))
    }

    private func hexString(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}
