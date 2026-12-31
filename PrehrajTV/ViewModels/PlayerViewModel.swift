import Foundation
import Observation
import SwiftUI

enum PlayerDrawerTab: String, CaseIterable, Identifiable {
    case mirrors = "Zdroj"
    case audioSubtitles = "Zvuk a titulky"
    case video = "Obraz"
    case stats = "Stats for Nerds"

    var id: String { rawValue }
}

@MainActor
@Observable
final class PlayerViewModel {
    private let prehrajTo: PrehrajToServiceProtocol
    private let persistence: PersistenceStore
    private let engineFactory: VideoEngineFactory

    private(set) var context: PlayerLaunchContext
    private(set) var currentMirror: StreamMirror
    private(set) var currentStream: ResolvedStream
    private(set) var availableMirrors: [StreamMirror]

    private(set) var engine: VideoEngineProtocol
    private var hasAttemptedFallback = false

    // Live playback state mirrored for SwiftUI observation
    private(set) var isPlaying = false
    private(set) var isBuffering = true
    private(set) var currentTime: TimeInterval = 0
    private(set) var duration: TimeInterval = 0
    private(set) var playbackRate: Float = 1.0
    private(set) var aspectMode: AspectMode = .fit
    private(set) var subtitleOffsetMs: Int = 0
    private(set) var activeSubtitleText: String?
    private(set) var audioTracks: [AudioTrackInfo] = []
    private(set) var subtitleTracks: [SubtitleTrackInfo] = []
    private(set) var stats = PlaybackStats()
    private(set) var errorMessage: String?

    // OSD & Drawer state
    var isOSDVisible: Bool = true
    var isDrawerOpen: Bool = false
    var selectedDrawerTab: PlayerDrawerTab = .mirrors
    var showStatsOverlay: Bool = false
    var isSwitchingMirror: Bool = false

    // Scrubbing state
    var isScrubbing: Bool = false
    var scrubPreviewTime: TimeInterval = 0

    // Skip Intro & Up Next
    private(set) var introRange: IntroRange?
    private(set) var nextEpisode: TMDBEpisode?
    private(set) var showUpNextOverlay: Bool = false
    private(set) var upNextCountdown: Int = 15
    private(set) var isLoadingNextEpisode: Bool = false
    private var upNextCancelled = false

    private var osdHideTask: Task<Void, Never>?
    private var upNextTimerTask: Task<Void, Never>?
    private var lastSavedProgressTime: TimeInterval = 0

    init(
        context: PlayerLaunchContext,
        prehrajTo: PrehrajToServiceProtocol,
        persistence: PersistenceStore,
        engineFactory: VideoEngineFactory
    ) {
        self.context = context
        self.currentMirror = context.initialMirror
        self.currentStream = context.initialResolvedStream
        self.availableMirrors = context.mirrors
        self.prehrajTo = prehrajTo
        self.persistence = persistence
        self.engineFactory = engineFactory

        self.engine = engineFactory.makeEngine(
            for: context.initialResolvedStream,
            preference: persistence.preferences.enginePreference
        )

        configureEpisodeHelpers()
        bindEngineCallbacks()
        engine.load(stream: context.initialResolvedStream, startAt: context.resumePosition)
        scheduleOSDAutoHide()
    }

    var subtitleStyle: SubtitleStyle {
        get { persistence.preferences.subtitleStyle }
        set { persistence.preferences.subtitleStyle = newValue }
    }

    var chapters: [ChapterMarker] {
        guard duration > 300 else { return [] }
        let step = duration / 5.0
        return (1..<5).map { idx in
            ChapterMarker(title: "Kapitola \(idx + 1)", startTime: step * Double(idx))
        }
    }

    var shouldShowSkipIntro: Bool {
        guard let introRange, !isDrawerOpen, !showUpNextOverlay else { return false }
        return introRange.contains(currentTime)
    }

    var estimatedEndTimeText: String {
        let remaining = max(0, duration - currentTime)
        let endDate = Date().addingTimeInterval(remaining / Double(max(playbackRate, 0.5)))
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return "Končí o \(formatter.string(from: endDate))"
    }

    var currentClockText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: Date())
    }

    // MARK: - Playback Controls

    func togglePlayPause() {
        engine.togglePlayPause()
        revealOSD()
    }

    func seek(by delta: TimeInterval) {
        let target = max(0, min(currentTime + delta, max(duration, 0)))
        scrubPreviewTime = target
        isScrubbing = true
        engine.seek(to: target)
        revealOSD()

        Task {
            try? await Task.sleep(for: .milliseconds(900))
            isScrubbing = false
        }
    }

    func seek(to time: TimeInterval) {
        engine.seek(to: time)
        revealOSD()
    }

    func skipIntro() {
        guard let introRange else { return }
        engine.seek(to: introRange.end)
        revealOSD()
    }

    func setRate(_ rate: Float) {
        engine.setRate(rate)
        playbackRate = rate
        revealOSD()
    }

    func setAspectMode(_ mode: AspectMode) {
        engine.setAspectMode(mode)
        aspectMode = mode
        revealOSD()
    }

    func selectAudioTrack(_ track: AudioTrackInfo) {
        engine.selectAudioTrack(id: track.id)
    }

    func selectSubtitleTrack(_ track: SubtitleTrackInfo?) {
        engine.selectSubtitleTrack(id: track?.id)
    }

    func adjustSubtitleOffset(by deltaMs: Int) {
        let next = max(-500, min(500, subtitleOffsetMs + deltaMs))
        engine.setSubtitleOffsetMs(next)
        subtitleOffsetMs = next
    }

    func resetSubtitleOffset() {
        engine.setSubtitleOffsetMs(0)
        subtitleOffsetMs = 0
    }

    // MARK: - Live Mirror Switching

    func switchMirror(to mirror: StreamMirror) async {
        guard mirror.id != currentMirror.id else { return }
        let savedTimestamp = currentTime
        isSwitchingMirror = true
        errorMessage = nil

        do {
            let resolved = try await prehrajTo.resolveStreamURL(for: mirror)
            currentMirror = mirror
            currentStream = resolved
            hasAttemptedFallback = false

            engine.stop()
            engine = engineFactory.makeEngine(
                for: resolved,
                preference: persistence.preferences.enginePreference
            )
            bindEngineCallbacks()
            engine.load(stream: resolved, startAt: savedTimestamp)
            isDrawerOpen = false
            revealOSD()
        } catch {
            errorMessage = error.localizedDescription
        }

        isSwitchingMirror = false
    }

    // MARK: - Up Next Episode

    func cancelUpNext() {
        upNextCancelled = true
        showUpNextOverlay = false
        upNextTimerTask?.cancel()
    }

    func playNextEpisodeNow() async {
        guard let nextEp = nextEpisode else { return }
        upNextTimerTask?.cancel()
        showUpNextOverlay = false
        isLoadingNextEpisode = true
        errorMessage = nil
        saveProgress(force: true)

        do {
            let mirrors = try await prehrajTo.searchMirrorsSmart(
                localizedTitle: context.title,
                originalTitle: context.originalTitle,
                year: context.releaseYear,
                season: nextEp.seasonNumber,
                episode: nextEp.episodeNumber
            )
            guard let best = mirrors.first else {
                errorMessage = "Pre \(nextEp.codeString) sa nenašiel žiadny zdroj na Prehraj.to."
                isLoadingNextEpisode = false
                return
            }
            let resolved = try await prehrajTo.resolveStreamURL(for: best)

            let updatedContext = PlayerLaunchContext(
                tmdbId: context.tmdbId,
                mediaType: .tv,
                title: context.title,
                subtitle: "\(nextEp.codeString) • \(nextEp.name)",
                originalTitle: context.originalTitle,
                releaseYear: context.releaseYear,
                posterPath: context.posterPath,
                backdropPath: context.backdropPath,
                seasonNumber: nextEp.seasonNumber,
                episodeNumber: nextEp.episodeNumber,
                seasonEpisodes: context.seasonEpisodes,
                mirrors: mirrors,
                initialMirror: best,
                initialResolvedStream: resolved,
                resumePosition: 0
            )

            context = updatedContext
            availableMirrors = mirrors
            currentMirror = best
            currentStream = resolved
            upNextCancelled = false
            hasAttemptedFallback = false
            configureEpisodeHelpers()

            engine.stop()
            engine = engineFactory.makeEngine(
                for: resolved,
                preference: persistence.preferences.enginePreference
            )
            bindEngineCallbacks()
            engine.load(stream: resolved, startAt: 0)
            revealOSD()
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoadingNextEpisode = false
    }

    // MARK: - OSD & Lifecycle

    func revealOSD() {
        withAnimation(.easeOut(duration: 0.25)) {
            isOSDVisible = true
        }
        scheduleOSDAutoHide()
    }

    func openDrawer(tab: PlayerDrawerTab = .mirrors) {
        selectedDrawerTab = tab
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            isDrawerOpen = true
            isOSDVisible = true
        }
        osdHideTask?.cancel()
    }

    func closeDrawer() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            isDrawerOpen = false
        }
        scheduleOSDAutoHide()
    }

    func teardown() {
        saveProgress(force: true)
        osdHideTask?.cancel()
        upNextTimerTask?.cancel()
        engine.stop()
    }

    // MARK: - Private Helpers

    private func bindEngineCallbacks() {
        engine.onStateChange = { [weak self] in
            guard let self else { return }
            self.isPlaying = self.engine.isPlaying
            self.isBuffering = self.engine.isBuffering
            self.currentTime = self.engine.currentTime
            self.duration = self.engine.duration
            self.playbackRate = self.engine.playbackRate
            self.aspectMode = self.engine.aspectMode
            self.subtitleOffsetMs = self.engine.subtitleOffsetMs
            self.activeSubtitleText = self.engine.activeExternalSubtitleText
            self.audioTracks = self.engine.audioTracks
            self.subtitleTracks = self.engine.subtitleTracks
            self.stats = self.engine.stats
            if let err = self.engine.errorMessage {
                self.errorMessage = err
            }

            self.saveProgress(force: false)
            self.evaluateUpNextTrigger()
        }

        engine.onDecodeFailure = { [weak self] reason in
            guard let self else { return }
            if !self.hasAttemptedFallback, let fallback = self.engineFactory.makeFallbackEngine() {
                self.hasAttemptedFallback = true
                let pos = self.currentTime
                self.engine.stop()
                self.engine = fallback
                self.bindEngineCallbacks()
                self.engine.load(stream: self.currentStream, startAt: pos)
            } else {
                self.errorMessage = "Chyba prehrávania: \(reason)"
            }
        }

        engine.onPlaybackEnded = { [weak self] in
            guard let self else { return }
            self.saveProgress(force: true)
            if self.nextEpisode != nil && !self.upNextCancelled {
                Task { await self.playNextEpisodeNow() }
            }
        }
    }

    private func configureEpisodeHelpers() {
        // Default intro window for series episodes (can be refined when intro markers are supplied)
        if context.mediaType == .tv {
            introRange = IntroRange(start: 20, end: 110)
            if let currentEp = context.episodeNumber {
                nextEpisode = context.seasonEpisodes.first(where: { $0.episodeNumber == currentEp + 1 })
            } else {
                nextEpisode = nil
            }
        } else {
            introRange = nil
            nextEpisode = nil
        }
    }

    private func evaluateUpNextTrigger() {
        guard let _ = nextEpisode,
              !upNextCancelled,
              !showUpNextOverlay,
              duration > 120,
              (duration - currentTime) <= 45,
              (duration - currentTime) > 1 else { return }

        showUpNextOverlay = true
        upNextCountdown = 15
        upNextTimerTask?.cancel()
        upNextTimerTask = Task {
            while upNextCountdown > 0 && !Task.isCancelled && showUpNextOverlay {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, showUpNextOverlay else { return }
                upNextCountdown -= 1
            }
            if !Task.isCancelled && showUpNextOverlay {
                await playNextEpisodeNow()
            }
        }
    }

    private func scheduleOSDAutoHide() {
        osdHideTask?.cancel()
        guard !isDrawerOpen else { return }
        osdHideTask = Task {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled, isPlaying, !isDrawerOpen, !isScrubbing else { return }
            withAnimation(.easeInOut(duration: 0.35)) {
                isOSDVisible = false
            }
        }
    }

    private func saveProgress(force: Bool) {
        guard duration > 10 else { return }
        if !force && abs(currentTime - lastSavedProgressTime) < 10 {
            return
        }
        lastSavedProgressTime = currentTime
        persistence.saveWatchProgress(
            tmdbId: context.tmdbId,
            mediaType: context.mediaType,
            title: context.title,
            originalTitle: context.originalTitle,
            subtitle: context.subtitle,
            posterPath: context.posterPath,
            backdropPath: context.backdropPath,
            seasonNumber: context.seasonNumber,
            episodeNumber: context.episodeNumber,
            positionSeconds: currentTime,
            durationSeconds: duration,
            lastMirrorTitle: currentMirror.title
        )
    }
}
