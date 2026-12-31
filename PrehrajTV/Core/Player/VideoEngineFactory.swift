import Foundation

@MainActor
final class VideoEngineFactory {
    func makeEngine(
        for stream: ResolvedStream,
        preference: PlaybackEnginePreference
    ) -> VideoEngineProtocol {
        switch preference {
        case .avPlayer:
            return AVPlayerEngine()
        case .advanced:
            return KSPlayerEngine()
        case .auto:
            if stream.requiresAdvancedEngine && KSPlayerEngine.isExternalBackendAvailable {
                return KSPlayerEngine()
            }
            return AVPlayerEngine()
        }
    }

    func makeFallbackEngine() -> VideoEngineProtocol? {
        guard KSPlayerEngine.isExternalBackendAvailable else { return nil }
        return KSPlayerEngine()
    }
}
