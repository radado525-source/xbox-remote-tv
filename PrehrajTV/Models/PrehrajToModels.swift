import Foundation

enum AccountTier: String, Codable, Sendable {
    case premium
    case standard
    case guest

    var displayLabel: String {
        switch self {
        case .premium: return "PREMIUM / VIP"
        case .standard: return "Štandardný účet"
        case .guest: return "Neprihlásený"
        }
    }

    var isPremium: Bool { self == .premium }
}

struct AccountSession: Codable, Sendable, Equatable {
    let username: String
    let cookiesCount: Int
    let authenticatedAt: Date
    let isImportedCookieSession: Bool
}

struct AccountProfile: Codable, Sendable, Equatable {
    let username: String
    let email: String?
    let tier: AccountTier
    let expiresAtText: String?
    let remainingCreditText: String?
    let lastVerifiedAt: Date

    var isPremium: Bool { tier == .premium }
}

enum VideoResolution: Int, Codable, Comparable, CaseIterable, Sendable {
    case unknown = 0
    case sd480 = 480
    case hd720 = 720
    case fhd1080 = 1080
    case uhd4K = 2160

    static func < (lhs: VideoResolution, rhs: VideoResolution) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var badgeText: String {
        switch self {
        case .uhd4K: return "4K"
        case .fhd1080: return "1080p"
        case .hd720: return "720p"
        case .sd480: return "480p"
        case .unknown: return "SD"
        }
    }
}

enum HDRFormat: String, Codable, Hashable, Sendable {
    case dolbyVision = "DV"
    case hdr10Plus = "HDR10+"
    case hdr10 = "HDR10"
}

enum AudioFormat: String, Codable, Hashable, Sendable {
    case atmos = "Atmos"
    case trueHD = "TrueHD"
    case dtsHD = "DTS-HD"
    case dts = "DTS"
    case ddPlus51 = "DD+ 5.1"
    case ac3 = "AC3 5.1"
    case aac = "AAC"
}

enum LanguageTag: String, Codable, Hashable, Sendable {
    case sk = "SK"
    case cz = "CZ"
    case en = "EN"
    case multi = "MULTI"
    case skSub = "SK tit"
    case czSub = "CZ tit"

    var flagEmoji: String {
        switch self {
        case .sk, .skSub: return "🇸🇰"
        case .cz, .czSub: return "🇨🇿"
        case .en: return "🇬🇧"
        case .multi: return "🌐"
        }
    }
}

struct StreamMirror: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let title: String
    let pageURL: URL
    let thumbnailURL: URL?
    let durationText: String?
    let fileSizeText: String?
    let fileSizeBytes: Int64?
    let resolution: VideoResolution
    let hdrFormats: [HDRFormat]
    let audioFormat: AudioFormat?
    let languages: [LanguageTag]
    let fileExtension: String?
    let isVIPFastStream: Bool
    let matchScore: Double

    var containerHint: String {
        if let ext = fileExtension?.lowercased(), !ext.isEmpty {
            return ext
        }
        let lower = title.lowercased()
        if lower.contains(".mkv") { return "mkv" }
        if lower.contains(".avi") { return "avi" }
        if lower.contains(".m3u8") { return "m3u8" }
        return "mp4"
    }
}

struct ExternalSubtitleTrack: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let label: String
    let languageCode: String
    let url: URL
}

struct ResolvedStream: Codable, Hashable, Sendable {
    let mirror: StreamMirror
    let streamURL: URL
    let httpHeaders: [String: String]
    let externalSubtitles: [ExternalSubtitleTrack]
    let isVIPResolved: Bool
    let resolvedAt: Date

    var requiresAdvancedEngine: Bool {
        let ext = streamURL.pathExtension.lowercased()
        let hint = mirror.containerHint.lowercased()
        let isUnsupportedContainer = ["mkv", "avi", "flv", "wmv", "webm"].contains(ext) || ["mkv", "avi"].contains(hint)
        let isUnsupportedAudio = mirror.audioFormat == .dts || mirror.audioFormat == .dtsHD || mirror.audioFormat == .trueHD
        return isUnsupportedContainer || isUnsupportedAudio
    }
}
