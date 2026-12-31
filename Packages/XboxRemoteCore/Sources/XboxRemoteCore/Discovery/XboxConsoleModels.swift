import Foundation

public enum ConsolePowerState: String, Codable, Equatable, Sendable {
    case on = "On"
    case connectedStandby = "ConnectedStandby"
    case off = "Off"
    case systemUpdate = "SystemUpdate"
    case unknown = "Unknown"

    public init(rawOrUnknown: String) {
        self = ConsolePowerState(rawValue: rawOrUnknown) ?? .unknown
    }

    public var displayLabel: String {
        switch self {
        case .on:
            return "Powered On"
        case .connectedStandby:
            return "Standby (Instant-On)"
        case .off:
            return "Energy Saver / Off"
        case .systemUpdate:
            return "Updating"
        case .unknown:
            return "Unknown"
        }
    }

    public var isReadyToStream: Bool {
        self == .on
    }
}

public struct XboxConsole: Codable, Equatable, Identifiable, Sendable {
    public var id: String { serverId }
    public let serverId: String
    public let deviceName: String
    public let consoleType: String
    public let powerState: ConsolePowerState
    public let playPath: String?
    public let outOfHomeWarning: Bool
    public let wirelessWarning: Bool
    public let isDevKit: Bool

    public init(
        serverId: String,
        deviceName: String,
        consoleType: String,
        powerState: ConsolePowerState,
        playPath: String? = nil,
        outOfHomeWarning: Bool = false,
        wirelessWarning: Bool = false,
        isDevKit: Bool = false
    ) {
        self.serverId = serverId
        self.deviceName = deviceName
        self.consoleType = consoleType
        self.powerState = powerState
        self.playPath = playPath
        self.outOfHomeWarning = outOfHomeWarning
        self.wirelessWarning = wirelessWarning
        self.isDevKit = isDevKit
    }

    enum CodingKeys: String, CodingKey {
        case serverId
        case id
        case deviceName
        case name
        case consoleType
        case powerState
        case playPath
        case outOfHomeWarning
        case wirelessWarning
        case isDevKit
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let resolvedId = try container.decodeIfPresent(String.self, forKey: .serverId)
            ?? container.decode(String.self, forKey: .id)
        let resolvedName = try container.decodeIfPresent(String.self, forKey: .deviceName)
            ?? container.decodeIfPresent(String.self, forKey: .name)
            ?? "Xbox Console"
        let resolvedType = try container.decodeIfPresent(String.self, forKey: .consoleType) ?? "XboxSeriesS"
        let rawPower = try container.decodeIfPresent(String.self, forKey: .powerState) ?? "Unknown"

        self.serverId = resolvedId
        self.deviceName = resolvedName
        self.consoleType = resolvedType
        self.powerState = ConsolePowerState(rawOrUnknown: rawPower)
        self.playPath = try container.decodeIfPresent(String.self, forKey: .playPath)
        self.outOfHomeWarning = try container.decodeIfPresent(Bool.self, forKey: .outOfHomeWarning) ?? false
        self.wirelessWarning = try container.decodeIfPresent(Bool.self, forKey: .wirelessWarning) ?? false
        self.isDevKit = try container.decodeIfPresent(Bool.self, forKey: .isDevKit) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(serverId, forKey: .serverId)
        try container.encode(deviceName, forKey: .deviceName)
        try container.encode(consoleType, forKey: .consoleType)
        try container.encode(powerState.rawValue, forKey: .powerState)
        try container.encodeIfPresent(playPath, forKey: .playPath)
        try container.encode(outOfHomeWarning, forKey: .outOfHomeWarning)
        try container.encode(wirelessWarning, forKey: .wirelessWarning)
        try container.encode(isDevKit, forKey: .isDevKit)
    }

    public var friendlyModelName: String {
        switch consoleType {
        case "XboxSeriesS":
            return "Xbox Series S"
        case "XboxSeriesX":
            return "Xbox Series X"
        case "XboxOneX":
            return "Xbox One X"
        case "XboxOneS":
            return "Xbox One S"
        case "XboxOne":
            return "Xbox One"
        default:
            return consoleType
        }
    }
}

public struct HomeServersResponse: Codable, Equatable, Sendable {
    public let totalItems: Int?
    public let results: [XboxConsole]
    public let continuationToken: String?
}

public struct XCCSDevicesResponse: Codable, Equatable, Sendable {
    public let result: [XboxConsole]?
}

public struct XboxUserProfile: Codable, Equatable, Sendable {
    public let xuid: String
    public let gamertag: String
    public let displayName: String
    public let gamerscore: String
    public let gamerpicURL: URL?

    public init(
        xuid: String,
        gamertag: String,
        displayName: String,
        gamerscore: String,
        gamerpicURL: URL? = nil
    ) {
        self.xuid = xuid
        self.gamertag = gamertag
        self.displayName = displayName
        self.gamerscore = gamerscore
        self.gamerpicURL = gamerpicURL
    }
}

public struct RecentGameTitle: Codable, Equatable, Identifiable, Sendable {
    public var id: String { titleId }
    public let titleId: String
    public let name: String
    public let displayImageURL: URL?
    public let lastTimePlayed: Date?
    public let currentGamerscore: Int?
    public let maxGamerscore: Int?

    public init(
        titleId: String,
        name: String,
        displayImageURL: URL? = nil,
        lastTimePlayed: Date? = nil,
        currentGamerscore: Int? = nil,
        maxGamerscore: Int? = nil
    ) {
        self.titleId = titleId
        self.name = name
        self.displayImageURL = displayImageURL
        self.lastTimePlayed = lastTimePlayed
        self.currentGamerscore = currentGamerscore
        self.maxGamerscore = maxGamerscore
    }
}
