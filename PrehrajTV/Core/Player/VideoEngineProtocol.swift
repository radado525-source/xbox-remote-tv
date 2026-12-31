import Foundation
import SwiftUI

@MainActor
protocol VideoEngineProtocol: AnyObject {
    var engineDisplayName: String { get }
    var isPlaying: Bool { get }
    var isBuffering: Bool { get }
    var currentTime: TimeInterval { get }
    var duration: TimeInterval { get }
    var playbackRate: Float { get }
    var aspectMode: AspectMode { get }
    var subtitleOffsetMs: Int { get }
    var activeExternalSubtitleText: String? { get }
    var audioTracks: [AudioTrackInfo] { get }
    var subtitleTracks: [SubtitleTrackInfo] { get }
    var stats: PlaybackStats { get }
    var errorMessage: String? { get }

    var onStateChange: (() -> Void)? { get set }
    var onDecodeFailure: ((String) -> Void)? { get set }
    var onPlaybackEnded: (() -> Void)? { get set }

    func load(stream: ResolvedStream, startAt position: TimeInterval)
    func play()
    func pause()
    func togglePlayPause()
    func seek(to time: TimeInterval)
    func setRate(_ rate: Float)
    func selectAudioTrack(id: String)
    func selectSubtitleTrack(id: String?)
    func setSubtitleOffsetMs(_ offsetMs: Int)
    func setAspectMode(_ mode: AspectMode)
    func stop()
    func makeVideoView() -> AnyView
}
