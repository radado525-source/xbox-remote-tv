import Foundation

public struct InputReportType: OptionSet, Equatable, Sendable {
    public let rawValue: UInt16

    public init(rawValue: UInt16) {
        self.rawValue = rawValue
    }

    public static let none           = InputReportType([])
    public static let metadata       = InputReportType(rawValue: 1)
    public static let gamepad        = InputReportType(rawValue: 2)
    public static let pointer        = InputReportType(rawValue: 4)
    public static let clientMetadata = InputReportType(rawValue: 8)
    public static let serverMetadata = InputReportType(rawValue: 16)
    public static let mouse          = InputReportType(rawValue: 32)
    public static let keyboard       = InputReportType(rawValue: 64)
    public static let vibration      = InputReportType(rawValue: 128)
    public static let sensor         = InputReportType(rawValue: 256)
}

public struct GamepadButtonMask: OptionSet, Equatable, Sendable {
    public let rawValue: UInt16

    public init(rawValue: UInt16) {
        self.rawValue = rawValue
    }

    public static let nexus         = GamepadButtonMask(rawValue: 2)
    public static let menu          = GamepadButtonMask(rawValue: 4)
    public static let view          = GamepadButtonMask(rawValue: 8)
    public static let a             = GamepadButtonMask(rawValue: 16)
    public static let b             = GamepadButtonMask(rawValue: 32)
    public static let x             = GamepadButtonMask(rawValue: 64)
    public static let y             = GamepadButtonMask(rawValue: 128)
    public static let dpadUp        = GamepadButtonMask(rawValue: 256)
    public static let dpadDown      = GamepadButtonMask(rawValue: 512)
    public static let dpadLeft      = GamepadButtonMask(rawValue: 1024)
    public static let dpadRight     = GamepadButtonMask(rawValue: 2048)
    public static let leftShoulder  = GamepadButtonMask(rawValue: 4096)
    public static let rightShoulder = GamepadButtonMask(rawValue: 8192)
    public static let leftThumb     = GamepadButtonMask(rawValue: 16384)
    public static let rightThumb    = GamepadButtonMask(rawValue: 32768)
}

public struct GamepadPhysicalityMask: OptionSet, Equatable, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let dpadUp          = GamepadPhysicalityMask(rawValue: 0x0000_0001)
    public static let dpadDown        = GamepadPhysicalityMask(rawValue: 0x0000_0002)
    public static let dpadLeft        = GamepadPhysicalityMask(rawValue: 0x0000_0004)
    public static let dpadRight       = GamepadPhysicalityMask(rawValue: 0x0000_0008)
    public static let menu            = GamepadPhysicalityMask(rawValue: 0x0000_0010)
    public static let view            = GamepadPhysicalityMask(rawValue: 0x0000_0020)
    public static let leftThumb       = GamepadPhysicalityMask(rawValue: 0x0000_0040)
    public static let rightThumb      = GamepadPhysicalityMask(rawValue: 0x0000_0080)
    public static let leftShoulder    = GamepadPhysicalityMask(rawValue: 0x0000_0100)
    public static let rightShoulder   = GamepadPhysicalityMask(rawValue: 0x0000_0200)
    public static let nexus           = GamepadPhysicalityMask(rawValue: 0x0000_0400)
    public static let misc            = GamepadPhysicalityMask(rawValue: 0x0000_0800)
    public static let a               = GamepadPhysicalityMask(rawValue: 0x0000_1000)
    public static let b               = GamepadPhysicalityMask(rawValue: 0x0000_2000)
    public static let x               = GamepadPhysicalityMask(rawValue: 0x0000_4000)
    public static let y               = GamepadPhysicalityMask(rawValue: 0x0000_8000)
    public static let leftTrigger     = GamepadPhysicalityMask(rawValue: 0x0001_0000)
    public static let rightTrigger    = GamepadPhysicalityMask(rawValue: 0x0002_0000)
    public static let leftThumbXAxis  = GamepadPhysicalityMask(rawValue: 0x0004_0000)
    public static let leftThumbYAxis  = GamepadPhysicalityMask(rawValue: 0x0008_0000)
    public static let rightThumbXAxis = GamepadPhysicalityMask(rawValue: 0x0010_0000)
    public static let rightThumbYAxis = GamepadPhysicalityMask(rawValue: 0x0020_0000)
}

/// Represents one Xbox controller input state using Cartesian stick axes
/// (`+1.0` = Right / Up, `-1.0` = Left / Down, matching Apple's `GCExtendedGamepad`).
public struct GamepadInputState: Equatable, Sendable {
    public var gamepadIndex: UInt8
    public var buttons: GamepadButtonMask
    public var leftThumbX: Float
    public var leftThumbY: Float
    public var rightThumbX: Float
    public var rightThumbY: Float
    public var leftTrigger: Float
    public var rightTrigger: Float

    public init(
        gamepadIndex: UInt8 = 0,
        buttons: GamepadButtonMask = [],
        leftThumbX: Float = 0,
        leftThumbY: Float = 0,
        rightThumbX: Float = 0,
        rightThumbY: Float = 0,
        leftTrigger: Float = 0,
        rightTrigger: Float = 0
    ) {
        self.gamepadIndex = gamepadIndex
        self.buttons = buttons
        self.leftThumbX = leftThumbX
        self.leftThumbY = leftThumbY
        self.rightThumbX = rightThumbX
        self.rightThumbY = rightThumbY
        self.leftTrigger = leftTrigger
        self.rightTrigger = rightTrigger
    }

    public func computePhysicality(deadzone: Float = 0) -> GamepadPhysicalityMask {
        var mask = GamepadPhysicalityMask()
        if buttons.contains(.dpadUp) { mask.insert(.dpadUp) }
        if buttons.contains(.dpadDown) { mask.insert(.dpadDown) }
        if buttons.contains(.dpadLeft) { mask.insert(.dpadLeft) }
        if buttons.contains(.dpadRight) { mask.insert(.dpadRight) }
        if buttons.contains(.menu) { mask.insert(.menu) }
        if buttons.contains(.view) { mask.insert(.view) }
        if buttons.contains(.leftThumb) { mask.insert(.leftThumb) }
        if buttons.contains(.rightThumb) { mask.insert(.rightThumb) }
        if buttons.contains(.leftShoulder) { mask.insert(.leftShoulder) }
        if buttons.contains(.rightShoulder) { mask.insert(.rightShoulder) }
        if buttons.contains(.nexus) { mask.insert(.nexus) }
        if buttons.contains(.a) { mask.insert(.a) }
        if buttons.contains(.b) { mask.insert(.b) }
        if buttons.contains(.x) { mask.insert(.x) }
        if buttons.contains(.y) { mask.insert(.y) }
        if leftTrigger > 0 { mask.insert(.leftTrigger) }
        if rightTrigger > 0 { mask.insert(.rightTrigger) }

        if hypot(leftThumbX, leftThumbY) > deadzone {
            mask.insert([.leftThumbXAxis, .leftThumbYAxis])
        }
        if hypot(rightThumbX, rightThumbY) > deadzone {
            mask.insert([.rightThumbXAxis, .rightThumbYAxis])
        }
        return mask
    }
}

public struct VideoFrameMetadataReport: Equatable, Sendable {
    public let serverDataKey: UInt32
    public let firstFramePacketArrivalTimeMs: UInt32
    public let frameSubmittedTimeMs: UInt32
    public let frameDecodedTimeMs: UInt32
    public let frameRenderedTimeMs: UInt32
    public let framePacketTimeMs: UInt32
    public let frameDateNowMs: UInt32

    public init(
        serverDataKey: UInt32,
        firstFramePacketArrivalTimeMs: UInt32,
        frameSubmittedTimeMs: UInt32,
        frameDecodedTimeMs: UInt32,
        frameRenderedTimeMs: UInt32,
        framePacketTimeMs: UInt32,
        frameDateNowMs: UInt32
    ) {
        self.serverDataKey = serverDataKey
        self.firstFramePacketArrivalTimeMs = firstFramePacketArrivalTimeMs
        self.frameSubmittedTimeMs = frameSubmittedTimeMs
        self.frameDecodedTimeMs = frameDecodedTimeMs
        self.frameRenderedTimeMs = frameRenderedTimeMs
        self.framePacketTimeMs = framePacketTimeMs
        self.frameDateNowMs = frameDateNowMs
    }
}

public struct VibrationFeedbackReport: Equatable, Sendable {
    public let rumbleType: UInt8
    public let gamepadIndex: UInt8
    public let leftMotorPercent: Float
    public let rightMotorPercent: Float
    public let leftTriggerMotorPercent: Float
    public let rightTriggerMotorPercent: Float
    public let durationMs: UInt16
    public let delayMs: UInt16
    public let repeatCount: UInt8
}

public struct ServerVideoDimensionsReport: Equatable, Sendable {
    public let width: UInt32
    public let height: UInt32
}

public enum IncomingInputChannelEvent: Equatable, Sendable {
    case vibration(VibrationFeedbackReport)
    case serverMetadata(ServerVideoDimensionsReport)
    case unknown(reportType: UInt16)
}

public enum InputPacketEncoder {
    /// Encodes the initial 15-byte `ClientMetadata` handshake packet sent when the `input` DataChannel opens.
    public static func encodeClientMetadata(
        sequenceNumber: UInt32 = 0,
        timestampMs: Double,
        maxTouchPoints: UInt8 = 0
    ) -> Data {
        var buffer = Data(capacity: 15)
        appendUInt16LE(&buffer, InputReportType.clientMetadata.rawValue)
        appendUInt32LE(&buffer, sequenceNumber)
        appendFloat64LE(&buffer, timestampMs)
        buffer.append(maxTouchPoints)
        return buffer
    }

    /// Encodes combined `Metadata` (video timing telemetry) and `Gamepad` frames into a single Xbox input v8 packet.
    public static func encodeDataPacket(
        sequenceNumber: UInt32,
        timestampMs: Double,
        metadataFrames: [VideoFrameMetadataReport] = [],
        gamepadFrames: [GamepadInputState] = []
    ) -> Data {
        var reportType: InputReportType = .none
        var totalSize = 14

        let cappedMetadata = Array(metadataFrames.prefix(29))
        let cappedGamepad = Array(gamepadFrames.prefix(29))

        if !cappedMetadata.isEmpty {
            reportType.insert(.metadata)
            totalSize += 1 + (28 * cappedMetadata.count)
        }
        if !cappedGamepad.isEmpty {
            reportType.insert(.gamepad)
            totalSize += 1 + (23 * cappedGamepad.count)
        }

        var buffer = Data(capacity: totalSize)
        appendUInt16LE(&buffer, reportType.rawValue)
        appendUInt32LE(&buffer, sequenceNumber)
        appendFloat64LE(&buffer, timestampMs)

        if !cappedMetadata.isEmpty {
            buffer.append(UInt8(cappedMetadata.count))
            for frame in cappedMetadata {
                appendUInt32LE(&buffer, frame.serverDataKey)
                appendUInt32LE(&buffer, frame.firstFramePacketArrivalTimeMs)
                appendUInt32LE(&buffer, frame.frameSubmittedTimeMs)
                appendUInt32LE(&buffer, frame.frameDecodedTimeMs)
                appendUInt32LE(&buffer, frame.frameRenderedTimeMs)
                appendUInt32LE(&buffer, frame.framePacketTimeMs)
                appendUInt32LE(&buffer, frame.frameDateNowMs)
            }
        }

        if !cappedGamepad.isEmpty {
            buffer.append(UInt8(cappedGamepad.count))
            for gp in cappedGamepad {
                buffer.append(gp.gamepadIndex)
                appendUInt16LE(&buffer, gp.buttons.rawValue)
                appendInt16LE(&buffer, normalizeAxis(gp.leftThumbX))
                // Xbox wire protocol expects +32767 = Up and -32767 = Down (matching Cartesian/GCController +Y = Up).
                appendInt16LE(&buffer, normalizeAxis(gp.leftThumbY))
                appendInt16LE(&buffer, normalizeAxis(gp.rightThumbX))
                appendInt16LE(&buffer, normalizeAxis(gp.rightThumbY))
                appendUInt16LE(&buffer, normalizeTrigger(gp.leftTrigger))
                appendUInt16LE(&buffer, normalizeTrigger(gp.rightTrigger))
                appendUInt32LE(&buffer, gp.computePhysicality().rawValue)
                appendUInt32LE(&buffer, 0) // VirtualPhysicality = 0 for physical controllers
            }
        }

        return buffer
    }

    public static func decodeIncomingReport(_ data: Data) -> IncomingInputChannelEvent? {
        guard data.count >= 2 else { return nil }
        let reportType = readUInt16LE(data, offset: 0)

        if reportType == InputReportType.vibration.rawValue, data.count >= 13 {
            let rumbleType = data[2]
            let gamepadIndex = data[3]
            let leftMotor = Float(data[4]) / 100.0
            let rightMotor = Float(data[5]) / 100.0
            let leftTrigger = Float(data[6]) / 100.0
            let rightTrigger = Float(data[7]) / 100.0
            let durationMs = readUInt16LE(data, offset: 8)
            let delayMs = readUInt16LE(data, offset: 10)
            let repeatCount = data[12]

            return .vibration(
                VibrationFeedbackReport(
                    rumbleType: rumbleType,
                    gamepadIndex: gamepadIndex,
                    leftMotorPercent: min(1.0, max(0, leftMotor)),
                    rightMotorPercent: min(1.0, max(0, rightMotor)),
                    leftTriggerMotorPercent: min(1.0, max(0, leftTrigger)),
                    rightTriggerMotorPercent: min(1.0, max(0, rightTrigger)),
                    durationMs: durationMs,
                    delayMs: delayMs,
                    repeatCount: repeatCount
                )
            )
        }

        if reportType == InputReportType.serverMetadata.rawValue, data.count >= 10 {
            let height = readUInt32LE(data, offset: 2)
            let width = readUInt32LE(data, offset: 6)
            return .serverMetadata(ServerVideoDimensionsReport(width: width, height: height))
        }

        return .unknown(reportType: reportType)
    }

    public static func normalizeAxis(_ value: Float) -> Int16 {
        guard value.isFinite else { return 0 }
        let scaled = Double(value) * 32_767.0
        if scaled >= 32_767.0 { return 32_767 }
        if scaled <= -32_767.0 { return -32_767 }
        return Int16(scaled)
    }

    public static func normalizeTrigger(_ value: Float) -> UInt16 {
        guard value.isFinite, value > 0 else { return 0 }
        let scaled = Double(value) * 65_535.0
        if scaled >= 65_535.0 { return 65_535 }
        return UInt16(scaled)
    }

    private static func appendUInt16LE(_ data: inout Data, _ value: UInt16) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendInt16LE(_ data: inout Data, _ value: Int16) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendUInt32LE(_ data: inout Data, _ value: UInt32) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendFloat64LE(_ data: inout Data, _ value: Double) {
        var bits = value.bitPattern.littleEndian
        withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
    }

    private static func readUInt16LE(_ data: Data, offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ data: Data, offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}
