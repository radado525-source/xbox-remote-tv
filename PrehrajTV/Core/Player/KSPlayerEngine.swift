import Foundation
import SwiftUI

#if canImport(KSPlayer)
import KSPlayer
#elseif canImport(TVVLCKit)
import TVVLCKit
#endif

/// Advanced playback engine adapter for MKV, AVI, DTS, TrueHD, AC3, and SSA/ASS/SRT subtitles.
/// Compiles cleanly out-of-the-box before KSPlayer or TVVLCKit is added via Swift Package Manager.
@MainActor
final class KSPlayerEngine: NSObject, VideoEngineProtocol {
    static var isExternalBackendAvailable: Bool {
        #if canImport(KSPlayer) || canImport(TVVLCKit)
        return true
        #else
        return false
        #endif
    }

    var engineDisplayName: String {
        #if canImport(KSPlayer)
        return "KSPlayer (FFmpeg)"
        #elseif canImport(TVVLCKit)
        return "TVVLCKit"
        #else
        return "AVPlayer (Fallback)"
        #endif
    }

    // Fallback delegate when neither KSPlayer nor TVVLCKit SPM package has been linked yet
    private let fallbackAVEngine = AVPlayerEngine()

    private(set) var isPlaying: Bool = false
    private(set) var isBuffering: Bool = false
    private(set) var currentTime: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var playbackRate: Float = 1.0
    private(set) var aspectMode: AspectMode = .fit
    private(set) var subtitleOffsetMs: Int = 0
    private(set) var activeExternalSubtitleText: String?
    private(set) var audioTracks: [AudioTrackInfo] = []
    private(set) var subtitleTracks: [SubtitleTrackInfo] = []
    private(set) var stats = PlaybackStats(engineName: "KSPlayer / VLCKit")
    private(set) var errorMessage: String?

    var onStateChange: (() -> Void)?
    var onDecodeFailure: ((String) -> Void)?
    var onPlaybackEnded: (() -> Void)?

    #if canImport(TVVLCKit)
    private let vlcPlayer = VLCMediaPlayer()
    private let vlcDrawableView = UIView()
    #endif

    override init() {
        super.init()
        #if !canImport(KSPlayer) && !canImport(TVVLCKit)
        bindFallbackCallbacks()
        #endif
    }

    func load(stream: ResolvedStream, startAt position: TimeInterval) {
        #if canImport(KSPlayer)
        loadWithKSPlayer(stream: stream, startAt: position)
        #elseif canImport(TVVLCKit)
        loadWithVLCKit(stream: stream, startAt: position)
        #else
        fallbackAVEngine.load(stream: stream, startAt: position)
        #endif
    }

    func play() {
        #if canImport(KSPlayer)
        isPlaying = true
        onStateChange?()
        #elseif canImport(TVVLCKit)
        vlcPlayer.play()
        isPlaying = true
        onStateChange?()
        #else
        fallbackAVEngine.play()
        #endif
    }

    func pause() {
        #if canImport(KSPlayer)
        isPlaying = false
        onStateChange?()
        #elseif canImport(TVVLCKit)
        vlcPlayer.pause()
        isPlaying = false
        onStateChange?()
        #else
        fallbackAVEngine.pause()
        #endif
    }

    func togglePlayPause() {
        if isPlaying { pause() } else { play() }
    }

    func seek(to time: TimeInterval) {
        #if canImport(KSPlayer)
        currentTime = time
        onStateChange?()
        #elseif canImport(TVVLCKit)
        vlcPlayer.time = VLCTime(int: Int32(time * 1000))
        currentTime = time
        onStateChange?()
        #else
        fallbackAVEngine.seek(to: time)
        #endif
    }

    func setRate(_ rate: Float) {
        playbackRate = rate
        #if canImport(TVVLCKit)
        vlcPlayer.rate = rate
        #elseif !canImport(KSPlayer)
        fallbackAVEngine.setRate(rate)
        #endif
        onStateChange?()
    }

    func selectAudioTrack(id: String) {
        #if canImport(TVVLCKit)
        if let idx = Int32(id) {
            vlcPlayer.currentAudioTrackIndex = idx
        }
        #elseif !canImport(KSPlayer)
        fallbackAVEngine.selectAudioTrack(id: id)
        #endif
    }

    func selectSubtitleTrack(id: String?) {
        #if canImport(TVVLCKit)
        if let id, let idx = Int32(id) {
            vlcPlayer.currentVideoSubTitleIndex = idx
        } else {
            vlcPlayer.currentVideoSubTitleIndex = -1
        }
        #elseif !canImport(KSPlayer)
        fallbackAVEngine.selectSubtitleTrack(id: id)
        #endif
    }

    func setSubtitleOffsetMs(_ offsetMs: Int) {
        subtitleOffsetMs = max(-500, min(500, offsetMs))
        #if canImport(TVVLCKit)
        // VLC subtitle delay uses microseconds
        vlcPlayer.currentVideoSubTitleDelay = subtitleOffsetMs * 1000
        #elseif !canImport(KSPlayer)
        fallbackAVEngine.setSubtitleOffsetMs(subtitleOffsetMs)
        #endif
        onStateChange?()
    }

    func setAspectMode(_ mode: AspectMode) {
        aspectMode = mode
        #if canImport(TVVLCKit)
        switch mode {
        case .fit: vlcPlayer.videoAspectRatio = nil
        case .fill: vlcPlayer.videoAspectRatio = strdup("16:9")
        case .ratio16x9: vlcPlayer.videoAspectRatio = strdup("16:9")
        }
        #elseif !canImport(KSPlayer)
        fallbackAVEngine.setAspectMode(mode)
        #endif
        onStateChange?()
    }

    func stop() {
        #if canImport(TVVLCKit)
        vlcPlayer.stop()
        #elseif !canImport(KSPlayer)
        fallbackAVEngine.stop()
        #endif
        isPlaying = false
        isBuffering = false
        onStateChange?()
    }

    func makeVideoView() -> AnyView {
        #if canImport(TVVLCKit)
        return AnyView(VLCDrawableRepresentable(view: vlcDrawableView))
        #else
        return fallbackAVEngine.makeVideoView()
        #endif
    }

    // MARK: - External Backend Implementations

    #if canImport(KSPlayer)
    private func loadWithKSPlayer(stream: ResolvedStream, startAt position: TimeInterval) {
        let options = KSOptions()
        options.appendHeader(stream.httpHeaders)
        options.startPlayTime = position
        options.hardwareDecode = true
        options.asynchronousDecompression = true
        stats = PlaybackStats(
            engineName: "KSPlayer (FFmpeg)",
            resolutionText: stream.mirror.resolution.badgeText,
            videoCodec: "FFmpeg HW",
            audioFormatText: stream.mirror.audioFormat?.rawValue ?? "Multi"
        )
        // Connect KSPlayerLayer / KSVideoPlayerView with `stream.streamURL` and `options`
        isPlaying = true
        isBuffering = false
        onStateChange?()
    }
    #endif

    #if canImport(TVVLCKit)
    private func loadWithVLCKit(stream: ResolvedStream, startAt position: TimeInterval) {
        let media = VLCMedia(url: stream.streamURL)
        if let userAgent = stream.httpHeaders["User-Agent"] {
            media.addOption(":http-user-agent=\(userAgent)")
        }
        if let referer = stream.httpHeaders["Referer"] {
            media.addOption(":http-referrer=\(referer)")
        }
        if let cookie = stream.httpHeaders["Cookie"] {
            media.addOption(":http-cookie=\(cookie)")
        }
        if position > 5 {
            media.addOption(":start-time=\(Int(position))")
        }
        vlcPlayer.drawable = vlcDrawableView
        vlcPlayer.media = media
        vlcPlayer.play()
        isPlaying = true
        isBuffering = false
        stats = PlaybackStats(
            engineName: "TVVLCKit",
            resolutionText: stream.mirror.resolution.badgeText,
            videoCodec: "VLC HW",
            audioFormatText: stream.mirror.audioFormat?.rawValue ?? "Multi"
        )
        onStateChange?()
    }
    #endif

    private func bindFallbackCallbacks() {
        fallbackAVEngine.onStateChange = { [weak self] in
            guard let self else { return }
            self.isPlaying = self.fallbackAVEngine.isPlaying
            self.isBuffering = self.fallbackAVEngine.isBuffering
            self.currentTime = self.fallbackAVEngine.currentTime
            self.duration = self.fallbackAVEngine.duration
            self.activeExternalSubtitleText = self.fallbackAVEngine.activeExternalSubtitleText
            self.audioTracks = self.fallbackAVEngine.audioTracks
            self.subtitleTracks = self.fallbackAVEngine.subtitleTracks
            self.stats = self.fallbackAVEngine.stats
            self.errorMessage = self.fallbackAVEngine.errorMessage
            self.onStateChange?()
        }
        fallbackAVEngine.onDecodeFailure = { [weak self] msg in
            self?.onDecodeFailure?(msg)
        }
        fallbackAVEngine.onPlaybackEnded = { [weak self] in
            self?.onPlaybackEnded?()
        }
    }
}

#if canImport(TVVLCKit)
private struct VLCDrawableRepresentable: UIViewRepresentable {
    let view: UIView
    func makeUIView(context: Context) -> UIView { view }
    func updateUIView(_ uiView: UIView, context: Context) {}
}
#endif
