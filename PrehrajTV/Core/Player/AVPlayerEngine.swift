import AVFoundation
import Foundation
import SwiftUI
import UIKit

@MainActor
final class AVPlayerEngine: NSObject, VideoEngineProtocol {
    let engineDisplayName: String = "AVPlayer"

    private let player = AVPlayer()
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var accessLogObserver: NSObjectProtocol?

    private var currentStream: ResolvedStream?
    private var externalCues: [SubtitleCue] = []
    private var selectedExternalSubtitleId: String?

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
    private(set) var stats = PlaybackStats(engineName: "AVPlayer")
    private(set) var errorMessage: String?

    var onStateChange: (() -> Void)?
    var onDecodeFailure: ((String) -> Void)?
    var onPlaybackEnded: (() -> Void)?

    override init() {
        super.init()
        player.automaticallyWaitsToMinimizeStalling = true
        setupPeriodicTimeObserver()
    }

    deinit {
        if let token = timeObserver {
            player.removeTimeObserver(token)
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        if let accessLogObserver {
            NotificationCenter.default.removeObserver(accessLogObserver)
        }
    }

    func load(stream: ResolvedStream, startAt position: TimeInterval) {
        cleanupItemObservers()
        currentStream = stream
        errorMessage = nil
        isBuffering = true
        activeExternalSubtitleText = nil
        externalCues = []
        selectedExternalSubtitleId = nil
        stats = PlaybackStats(
            engineName: "AVPlayer",
            resolutionText: stream.mirror.resolution.badgeText,
            videoCodec: "HEVC / H.264",
            audioFormatText: stream.mirror.audioFormat?.rawValue ?? "AAC"
        )

        var assetOptions: [String: Any] = [:]
        if !stream.httpHeaders.isEmpty {
            assetOptions["AVURLAssetHTTPHeaderFieldsKey"] = stream.httpHeaders
        }
        let cookies = HTTPCookieStorage.shared.cookies(for: APIConfig.prehrajToBaseURL) ?? []
        if !cookies.isEmpty {
            assetOptions[AVURLAssetHTTPCookiesKey] = cookies
        }

        let asset = AVURLAsset(url: stream.streamURL, options: assetOptions)
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = 15

        observePlayerItem(item, startAt: position)
        player.replaceCurrentItem(with: item)
        player.playImmediately(atRate: playbackRate)

        onStateChange?()
    }

    func play() {
        player.playImmediately(atRate: playbackRate)
        isPlaying = true
        onStateChange?()
    }

    func pause() {
        player.pause()
        isPlaying = false
        onStateChange?()
    }

    func togglePlayPause() {
        if isPlaying { pause() } else { play() }
    }

    func seek(to time: TimeInterval) {
        let clamped = max(0, min(time, max(duration, 0)))
        let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.currentTime = clamped
                self.updateExternalSubtitleText()
                self.onStateChange?()
            }
        }
    }

    func setRate(_ rate: Float) {
        playbackRate = rate
        if isPlaying {
            player.rate = rate
        }
        onStateChange?()
    }

    func selectAudioTrack(id: String) {
        guard let item = player.currentItem else { return }
        Task {
            guard let group = try? await item.asset.loadMediaSelectionGroup(for: .audible) else { return }
            if let option = group.options.first(where: { trackIdentifier(for: $0) == id }) {
                item.select(option, in: group)
                await refreshMediaTracks(for: item)
            }
        }
    }

    func selectSubtitleTrack(id: String?) {
        guard let item = player.currentItem else { return }
        if id == nil {
            selectedExternalSubtitleId = nil
            externalCues = []
            activeExternalSubtitleText = nil
            Task {
                if let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) {
                    item.select(nil, in: group)
                }
                await refreshMediaTracks(for: item)
            }
            return
        }

        if let external = currentStream?.externalSubtitles.first(where: { $0.id == id }) {
            selectedExternalSubtitleId = external.id
            Task {
                if let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) {
                    item.select(nil, in: group)
                }
                let cues = await SubtitleOverlayParser.fetchAndParse(
                    url: external.url,
                    headers: currentStream?.httpHeaders ?? [:]
                )
                self.externalCues = cues
                self.updateExternalSubtitleText()
                await refreshMediaTracks(for: item)
            }
            return
        }

        selectedExternalSubtitleId = nil
        externalCues = []
        activeExternalSubtitleText = nil
        Task {
            if let group = try? await item.asset.loadMediaSelectionGroup(for: .legible),
               let option = group.options.first(where: { trackIdentifier(for: $0) == id }) {
                item.select(option, in: group)
            }
            await refreshMediaTracks(for: item)
        }
    }

    func setSubtitleOffsetMs(_ offsetMs: Int) {
        subtitleOffsetMs = max(-500, min(500, offsetMs))
        updateExternalSubtitleText()
        onStateChange?()
    }

    func setAspectMode(_ mode: AspectMode) {
        aspectMode = mode
        onStateChange?()
    }

    func stop() {
        player.pause()
        cleanupItemObservers()
        player.replaceCurrentItem(with: nil)
        isPlaying = false
        isBuffering = false
        activeExternalSubtitleText = nil
        onStateChange?()
    }

    func makeVideoView() -> AnyView {
        AnyView(AVPlayerLayerView(player: player, aspectMode: aspectMode))
    }

    // MARK: - Observers & Stats

    private func setupPeriodicTimeObserver() {
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] cmTime in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let sec = CMTimeGetSeconds(cmTime)
                if sec.isFinite {
                    self.currentTime = sec
                }
                if let item = self.player.currentItem {
                    let dur = CMTimeGetSeconds(item.duration)
                    if dur.isFinite && dur > 0 {
                        self.duration = dur
                    }
                    self.updateBufferAndStats(from: item)
                }
                self.updateExternalSubtitleText()
                self.onStateChange?()
            }
        }
    }

    private func observePlayerItem(_ item: AVPlayerItem, startAt position: TimeInterval) {
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch observedItem.status {
                case .readyToPlay:
                    self.isBuffering = false
                    let dur = CMTimeGetSeconds(observedItem.duration)
                    if dur.isFinite && dur > 0 {
                        self.duration = dur
                    }
                    if position > 5 {
                        self.seek(to: position)
                    }
                    await self.refreshMediaTracks(for: observedItem)
                    self.onStateChange?()
                case .failed:
                    self.isBuffering = false
                    let reason = observedItem.error?.localizedDescription ?? "Nepodarilo sa dekódovať stream"
                    self.errorMessage = reason
                    self.onDecodeFailure?(reason)
                    self.onStateChange?()
                default:
                    break
                }
            }
        }

        timeControlObservation = player.observe(\.timeControlStatus, options: [.new]) { [weak self] observedPlayer, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch observedPlayer.timeControlStatus {
                case .playing:
                    self.isPlaying = true
                    self.isBuffering = false
                case .paused:
                    self.isPlaying = false
                    self.isBuffering = false
                case .waitingToPlayAtSpecifiedRate:
                    self.isBuffering = true
                @unknown default:
                    break
                }
                self.onStateChange?()
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isPlaying = false
                self?.onPlaybackEnded?()
            }
        }

        accessLogObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemNewAccessLogEntry,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let currentItem = self.player.currentItem else { return }
                self.updateBufferAndStats(from: currentItem)
                self.onStateChange?()
            }
        }
    }

    private func cleanupItemObservers() {
        statusObservation?.invalidate()
        statusObservation = nil
        timeControlObservation?.invalidate()
        timeControlObservation = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        if let accessLogObserver {
            NotificationCenter.default.removeObserver(accessLogObserver)
            self.accessLogObserver = nil
        }
    }

    private func updateBufferAndStats(from item: AVPlayerItem) {
        if let range = item.loadedTimeRanges.first?.timeRangeValue {
            let bufferedEnd = CMTimeGetSeconds(range.start) + CMTimeGetSeconds(range.duration)
            stats.bufferSeconds = max(0, bufferedEnd - currentTime)
        }

        let size = item.presentationSize
        if size.width > 0 && size.height > 0 {
            stats.resolutionText = "\(Int(size.width))×\(Int(size.height))"
        }

        if let event = item.accessLog()?.events.last {
            let bitrate = event.observedBitrate > 0 ? event.observedBitrate : event.indicatedBitrate
            if bitrate > 0 {
                stats.bitrateMbps = bitrate / 1_000_000.0
            }
            stats.droppedFrames = event.numberOfDroppedVideoFrames
        }
    }

    private func refreshMediaTracks(for item: AVPlayerItem) async {
        var newAudio: [AudioTrackInfo] = []
        if let group = try? await item.asset.loadMediaSelectionGroup(for: .audible) {
            let selected = item.currentMediaSelection.selectedMediaOption(in: group)
            for option in group.options {
                newAudio.append(
                    AudioTrackInfo(
                        id: trackIdentifier(for: option),
                        title: option.displayName,
                        languageCode: option.extendedLanguageTag,
                        isSelected: option == selected
                    )
                )
            }
        }
        audioTracks = newAudio

        var newSubs: [SubtitleTrackInfo] = []
        if let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) {
            let selected = item.currentMediaSelection.selectedMediaOption(in: group)
            for option in group.options {
                newSubs.append(
                    SubtitleTrackInfo(
                        id: trackIdentifier(for: option),
                        title: option.displayName,
                        languageCode: option.extendedLanguageTag,
                        isExternal: false,
                        isSelected: selectedExternalSubtitleId == nil && option == selected
                    )
                )
            }
        }

        for ext in currentStream?.externalSubtitles ?? [] {
            newSubs.append(
                SubtitleTrackInfo(
                    id: ext.id,
                    title: ext.label,
                    languageCode: ext.languageCode,
                    isExternal: true,
                    isSelected: selectedExternalSubtitleId == ext.id
                )
            )
        }
        subtitleTracks = newSubs
        onStateChange?()
    }

    private func updateExternalSubtitleText() {
        guard selectedExternalSubtitleId != nil else {
            activeExternalSubtitleText = nil
            return
        }
        activeExternalSubtitleText = SubtitleOverlayParser.activeText(
            in: externalCues,
            at: currentTime,
            offsetMs: subtitleOffsetMs
        )
    }

    private func trackIdentifier(for option: AVMediaSelectionOption) -> String {
        "\(option.displayName)_\(option.extendedLanguageTag ?? "und")"
    }
}

private struct AVPlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    let aspectMode: AspectMode

    func makeUIView(context: Context) -> PlayerContainerUIView {
        let view = PlayerContainerUIView()
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ uiView: PlayerContainerUIView, context: Context) {
        uiView.playerLayer.player = player
        switch aspectMode {
        case .fit:
            uiView.playerLayer.videoGravity = .resizeAspect
        case .fill:
            uiView.playerLayer.videoGravity = .resizeAspectFill
        case .ratio16x9:
            uiView.playerLayer.videoGravity = .resize
        }
    }
}

private final class PlayerContainerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}
