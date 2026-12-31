import Foundation

public enum StreamResolutionPreset: Int, Codable, CaseIterable, Identifiable, Sendable {
    case p1080 = 1080
    case p720 = 720

    public var id: Int { rawValue }

    public var displayName: String {
        switch self {
        case .p1080:
            return "1080p Full HD"
        case .p720:
            return "720p HD (Low Bandwidth)"
        }
    }

    public var width: Int {
        switch self {
        case .p1080: return 1920
        case .p720: return 1280
        }
    }

    public var height: Int {
        switch self {
        case .p1080: return 1080
        case .p720: return 720
        }
    }

    /// Xbox Series S Home Remote Play unlocks 1080p60 when reporting the desktop/windows client profile.
    public var reportedOSName: String {
        switch self {
        case .p1080: return "windows"
        case .p720: return "android"
        }
    }
}

public enum H264ProfilePreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case high = "4d"
    case constrainedBaseline = "42e"
    case baseline = "420"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .high:
            return "H.264 High / Main (Best Quality)"
        case .constrainedBaseline:
            return "H.264 Constrained Baseline (Lowest Decode Latency)"
        case .baseline:
            return "H.264 Baseline (Maximum Compatibility)"
        }
    }
}

public struct StreamingQualitySettings: Codable, Equatable, Sendable {
    public var resolution: StreamResolutionPreset
    public var targetFPS: Int
    public var maxVideoBitrateKbps: Int
    public var automaticBitrate: Bool
    public var maxAudioBitrateKbps: Int
    public var stereoAudio: Bool
    public var h264Profile: H264ProfilePreference
    public var controllerPollingHz: Int
    public var stickDeadzone: Float
    public var enableHaptics: Bool
    public var showStatsOverlay: Bool
    public var autoReconnect: Bool
    public var preferIPv6: Bool
    public var preferredLocale: String

    public init(
        resolution: StreamResolutionPreset = .p1080,
        targetFPS: Int = 60,
        maxVideoBitrateKbps: Int = 15_000,
        automaticBitrate: Bool = true,
        maxAudioBitrateKbps: Int = 160,
        stereoAudio: Bool = true,
        h264Profile: H264ProfilePreference = .high,
        controllerPollingHz: Int = 125,
        stickDeadzone: Float = 0.08,
        enableHaptics: Bool = true,
        showStatsOverlay: Bool = false,
        autoReconnect: Bool = true,
        preferIPv6: Bool = false,
        preferredLocale: String = "en-US"
    ) {
        self.resolution = resolution
        self.targetFPS = targetFPS
        self.maxVideoBitrateKbps = maxVideoBitrateKbps
        self.automaticBitrate = automaticBitrate
        self.maxAudioBitrateKbps = maxAudioBitrateKbps
        self.stereoAudio = stereoAudio
        self.h264Profile = h264Profile
        self.controllerPollingHz = controllerPollingHz
        self.stickDeadzone = stickDeadzone
        self.enableHaptics = enableHaptics
        self.showStatsOverlay = showStatsOverlay
        self.autoReconnect = autoReconnect
        self.preferIPv6 = preferIPv6
        self.preferredLocale = preferredLocale
    }

    private static let storageKey = "com.xboxremotetv.qualitySettings"

    public static func load(from defaults: UserDefaults = .standard) -> StreamingQualitySettings {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(StreamingQualitySettings.self, from: data) else {
            return StreamingQualitySettings()
        }
        return decoded
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let encoded = try? JSONEncoder().encode(self) {
            defaults.set(encoded, forKey: Self.storageKey)
        }
    }
}

public enum DeviceInfoHeader {
    public static func jsonString(resolution: StreamResolutionPreset) -> String {
        let dict: [String: Any] = [
            "appInfo": [
                "env": [
                    "clientAppId": "www.xbox.com",
                    "clientAppType": "browser",
                    "clientAppVersion": "26.1.97",
                    "clientSdkVersion": "10.3.7",
                    "httpEnvironment": "prod",
                    "sdkInstallId": ""
                ]
            ],
            "dev": [
                "hw": [
                    "make": "Microsoft",
                    "model": "unknown",
                    "sdktype": "web"
                ],
                "os": [
                    "name": resolution.reportedOSName,
                    "ver": "22631.2715",
                    "platform": "desktop"
                ],
                "displayInfo": [
                    "dimensions": [
                        "widthInPixels": resolution.width,
                        "heightInPixels": resolution.height
                    ],
                    "pixelDensity": [
                        "dpiX": 1,
                        "dpiY": 1
                    ]
                ],
                "browser": [
                    "browserName": "chrome",
                    "browserVersion": "130.0"
                ]
            ]
        ]

        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let json = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return json
    }
}
