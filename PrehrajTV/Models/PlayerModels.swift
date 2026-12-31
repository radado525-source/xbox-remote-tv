import Foundation
import SwiftUI

enum PlaybackEnginePreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto = "auto"
    case avPlayer = "avplayer"
    case advanced = "advanced"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Auto (Odporúčané)"
        case .avPlayer: return "AVPlayer (Natívny)"
        case .advanced: return "KSPlayer / VLCKit"
        }
    }
}

enum PreferredResolution: String, Codable, CaseIterable, Identifiable, Sendable {
    case autoHighest = "auto"
    case uhd4K = "4k"
    case fhd1080 = "1080p"
    case hd720 = "720p"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .autoHighest: return "Auto / Najvyššia"
        case .uhd4K: return "4K UHD"
        case .fhd1080: return "1080p Full HD"
        case .hd720: return "720p HD"
        }
    }
}

enum PreferredLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case sk = "sk"
    case cz = "cz"
    case en = "en"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sk: return "Slovenčina (SK)"
        case .cz: return "Čeština (CZ)"
        case .en: return "Angličtina (EN)"
        }
    }
}

enum SubtitleColorOption: String, Codable, CaseIterable, Identifiable, Sendable {
    case white
    case yellow
    case cyan

    var id: String { rawValue }

    var title: String {
        switch self {
        case .white: return "Biela"
        case .yellow: return "Žltá"
        case .cyan: return "Azúrová"
        }
    }

    var swiftUIColor: Color {
        switch self {
        case .white: return .white
        case .yellow: return Color(red: 1.0, green: 0.92, blue: 0.35)
        case .cyan: return Color(red: 0.45, green: 0.92, blue: 1.0)
        }
    }
}

struct SubtitleStyle: Codable, Equatable, Sendable {
    var fontSize: Double = 36
    var backgroundOpacity: Double = 0.55
    var color: SubtitleColorOption = .white
}

enum AspectMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case fit = "fit"
    case fill = "fill"
    case ratio16x9 = "16:9"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fit: return "Prispôsobiť"
        case .fill: return "Vyplniť"
        case .ratio16x9: return "16:9"
        }
    }
}

struct AudioTrackInfo: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let languageCode: String?
    let isSelected: Bool
}

struct SubtitleTrackInfo: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let languageCode: String?
    let isExternal: Bool
    let isSelected: Bool
}

struct PlaybackStats: Equatable, Sendable {
    var engineName: String = "AVPlayer"
    var resolutionText: String = "—"
    var videoCodec: String = "—"
    var bitrateMbps: Double = 0
    var bufferSeconds: Double = 0
    var droppedFrames: Int = 0
    var audioFormatText: String = "—"
}

struct ChapterMarker: Identifiable, Hashable, Sendable {
    let id = UUID()
    let title: String
    let startTime: TimeInterval
}

struct IntroRange: Equatable, Sendable {
    let start: TimeInterval
    let end: TimeInterval

    func contains(_ time: TimeInterval) -> Bool {
        time >= start && time <= end
    }
}

struct PlayerLaunchContext: Identifiable, Hashable, Sendable {
    let id = UUID()
    let tmdbId: Int
    let mediaType: MediaType
    let title: String
    let subtitle: String?
    let originalTitle: String
    let releaseYear: Int?
    let posterPath: String?
    let backdropPath: String?
    let seasonNumber: Int?
    let episodeNumber: Int?
    let seasonEpisodes: [TMDBEpisode]
    let mirrors: [StreamMirror]
    let initialMirror: StreamMirror
    let initialResolvedStream: ResolvedStream
    let resumePosition: TimeInterval
}
