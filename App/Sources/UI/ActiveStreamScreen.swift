import AVFoundation
import CoreMedia
import CoreVideo
import GameController
import LiveKitWebRTC
import SwiftUI
import UIKit
import XboxRemoteCore

struct ActiveStreamScreen: View {
    @ObservedObject var viewModel: AppViewModel
    @State private var showStatsOverlay: Bool = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            HardwareVideoStreamRepresentable(
                videoTrack: viewModel.activeVideoTrack,
                isHUDVisible: viewModel.isStreamHUDVisible,
                onMenuButtonPressed: {
                    viewModel.isStreamHUDVisible.toggle()
                }
            )
            .ignoresSafeArea()

            // Connection / Reconnection Status Banner when not in steady streaming state
            if viewModel.streamPhase != .streaming {
                streamStatusOverlay
            }

            // Live Network Statistics Overlay (Top-Right)
            if showStatsOverlay || viewModel.qualitySettings.showStatsOverlay {
                VStack {
                    HStack {
                        Spacer()
                        NetworkStatsOverlayView(stats: viewModel.streamStatistics)
                    }
                    Spacer()
                }
                .padding(36)
                .allowsHitTesting(false)
            }

            // In-Stream Quick Command HUD (Summoned by Siri Remote Menu or holding View + Menu on Xbox Controller)
            if viewModel.isStreamHUDVisible {
                inStreamQuickMenu
            }
        }
        .onAppear {
            showStatsOverlay = viewModel.qualitySettings.showStatsOverlay
        }
    }

    private var streamStatusOverlay: some View {
        VStack(spacing: 24) {
            if case .failed(let message) = viewModel.streamPhase {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.orange)
                Text("Stream Interrupted")
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                Text(message)
                    .font(.system(size: 23))
                    .foregroundStyle(XboxTheme.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 820)

                HStack(spacing: 24) {
                    Button("Try Reconnecting") {
                        viewModel.triggerManualReconnect()
                    }
                    .buttonStyle(XboxPrimaryButtonStyle(prominent: true))

                    Button("Return to Dashboard") {
                        Task { await viewModel.disconnectStream() }
                    }
                    .buttonStyle(XboxPrimaryButtonStyle(prominent: false))
                }
            } else {
                ProgressView()
                    .scaleEffect(1.6)
                    .padding(.bottom, 8)
                Text(viewModel.streamPhase.statusTitle)
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                Text("Hold View + Menu on your Xbox Controller (or press Menu on Apple TV Remote) anytime for stream controls.")
                    .font(.system(size: 20))
                    .foregroundStyle(XboxTheme.secondaryText)
            }
        }
        .padding(48)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color.black.opacity(0.82))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(XboxTheme.xboxNeonGreen.opacity(0.45), lineWidth: 1.5)
        )
    }

    private var inStreamQuickMenu: some View {
        ZStack {
            Color.black.opacity(0.65)
                .ignoresSafeArea()

            VStack(spacing: 22) {
                Text("Xbox Remote Play Controls")
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                Text("Tip: Quick-tap View + Menu simultaneously during gameplay to press the Xbox Guide button.")
                    .font(.system(size: 20))
                    .foregroundStyle(XboxTheme.secondaryText)

                HStack(spacing: 22) {
                    Button("Resume Game") {
                        viewModel.isStreamHUDVisible = false
                    }
                    .buttonStyle(XboxPrimaryButtonStyle(prominent: true))

                    Button("Send Xbox Guide") {
                        viewModel.sendXboxGuideFromHUD()
                    }
                    .buttonStyle(XboxPrimaryButtonStyle(prominent: false))

                    Button(showStatsOverlay ? "Hide Stats" : "Show Stats") {
                        showStatsOverlay.toggle()
                        viewModel.qualitySettings.showStatsOverlay = showStatsOverlay
                    }
                    .buttonStyle(XboxPrimaryButtonStyle(prominent: false))
                }

                HStack(spacing: 22) {
                    Button("Refresh Video Frame") {
                        viewModel.forceKeyframeFromHUD()
                    }
                    .buttonStyle(XboxPrimaryButtonStyle(prominent: false))

                    Button("Reconnect") {
                        viewModel.triggerManualReconnect()
                    }
                    .buttonStyle(XboxPrimaryButtonStyle(prominent: false))

                    Button("Disconnect") {
                        Task { await viewModel.disconnectStream() }
                    }
                    .buttonStyle(XboxPrimaryButtonStyle(prominent: false))
                }
            }
            .padding(48)
            .background(
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(Color(red: 0.07, green: 0.10, blue: 0.12).opacity(0.96))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .stroke(XboxTheme.xboxNeonGreen.opacity(0.6), lineWidth: 2)
            )
        }
    }
}

struct NetworkStatsOverlayView: View {
    let stats: StreamStatisticsSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Circle()
                    .fill(stats.packetLossPercentage < 1.5 ? XboxTheme.xboxNeonGreen : Color.orange)
                    .frame(width: 10, height: 10)
                Text("\(stats.resolutionText) • \(Int(stats.framesPerSecond.rounded())) FPS • \(stats.videoCodec)")
                    .font(.system(size: 18, weight: .bold, design: .monospaced))
            }

            Text(String(
                format: "Bitrate: %.1f Mbps  |  RTT: %.0f ms  |  Jitter: %.1f ms",
                stats.videoBitrateMbps,
                stats.roundTripTimeMs,
                stats.jitterMs
            ))
            .font(.system(size: 16, weight: .medium, design: .monospaced))
            .foregroundStyle(Color.white.opacity(0.88))

            Text(String(
                format: "Loss: %.2f%% (%lld)  |  Dropped: %lld  |  Input: %d Hz",
                stats.packetLossPercentage,
                stats.packetsLost,
                stats.framesDropped,
                stats.controllerPollRateHz
            ))
            .font(.system(size: 15, weight: .regular, design: .monospaced))
            .foregroundStyle(XboxTheme.secondaryText)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.black.opacity(0.72))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
        )
    }
}

// MARK: - GCEventViewController + Zero-Copy AVSampleBufferDisplayLayer Hardware Renderer

struct HardwareVideoStreamRepresentable: UIViewControllerRepresentable {
    let videoTrack: LKRTCVideoTrack?
    let isHUDVisible: Bool
    let onMenuButtonPressed: () -> Void

    func makeUIViewController(context: Context) -> StreamHostViewController {
        let controller = StreamHostViewController()
        controller.onMenuButtonPressed = onMenuButtonPressed
        controller.update(videoTrack: videoTrack, isHUDVisible: isHUDVisible)
        return controller
    }

    func updateUIViewController(_ uiViewController: StreamHostViewController, context: Context) {
        uiViewController.onMenuButtonPressed = onMenuButtonPressed
        uiViewController.update(videoTrack: videoTrack, isHUDVisible: isHUDVisible)
    }
}

final class StreamHostViewController: GCEventViewController {
    var onMenuButtonPressed: (() -> Void)?

    let videoView = LowLatencyTVVideoView(frame: .zero)
    private weak var attachedTrack: LKRTCVideoTrack?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        // Route Xbox controller buttons (including B & Menu) directly to GCExtendedGamepad
        // instead of letting tvOS navigate UIKit focus or exit to the Apple TV Home Screen.
        controllerUserInteractionEnabled = false

        videoView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(videoView)

        NSLayoutConstraint.activate([
            videoView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            videoView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            videoView.topAnchor.constraint(equalTo: view.topAnchor),
            videoView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    func update(videoTrack: LKRTCVideoTrack?, isHUDVisible: Bool) {
        controllerUserInteractionEnabled = isHUDVisible

        if attachedTrack !== videoTrack {
            attachedTrack?.remove(videoView)
            attachedTrack = videoTrack
            videoTrack?.add(videoView)
        }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.contains(where: { $0.type == .menu }) {
            onMenuButtonPressed?()
            return
        }
        super.pressesBegan(presses, with: event)
    }

    deinit {
        attachedTrack?.remove(videoView)
    }
}

/// Native tvOS zero-copy hardware video renderer backed by `AVSampleBufferDisplayLayer`.
/// Enqueues VideoToolbox `CVPixelBuffer` frames with `kCMSampleAttachmentKey_DisplayImmediately`
/// for minimal glass-to-glass display latency on Apple TV 4K.
public final class LowLatencyTVVideoView: UIView, LKRTCVideoRenderer {
    override public class var layerClass: AnyClass {
        AVSampleBufferDisplayLayer.self
    }

    public var displayLayer: AVSampleBufferDisplayLayer {
        // Guaranteed by layerClass override above.
        layer as! AVSampleBufferDisplayLayer
    }

    private(set) public var enqueuedFrameCount: Int64 = 0

    override public init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        displayLayer.videoGravity = .resizeAspect
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func setSize(_ size: CGSize) {}

    public func renderFrame(_ frame: LKRTCVideoFrame?) {
        guard let frame,
              let pixelBuffer = Self.extractPixelBuffer(from: frame.buffer),
              let sampleBuffer = Self.makeImmediateSampleBuffer(from: pixelBuffer) else {
            return
        }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.displayLayer.status == .failed {
                self.displayLayer.flush()
            }
            self.displayLayer.enqueue(sampleBuffer)
            self.enqueuedFrameCount &+= 1
        }
    }

    private static func extractPixelBuffer(from buffer: LKRTCVideoFrameBuffer) -> CVPixelBuffer? {
        if let cvBuffer = buffer as? LKRTCCVPixelBuffer {
            return cvBuffer.pixelBuffer
        }

        // Software I420 fallback conversion to NV12 CVPixelBuffer via LKRTCYUVHelper
        let i420 = buffer.toI420()
        let width = Int(i420.width)
        let height = Int(i420.height)
        guard width > 0, height > 0 else { return nil }

        let attrs: [CFString: Any] = [
            kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any]
        ]
        var pixelBufferOut: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            attrs as CFDictionary,
            &pixelBufferOut
        )
        guard status == kCVReturnSuccess, let dstPixelBuffer = pixelBufferOut else {
            return nil
        }

        CVPixelBufferLockBaseAddress(dstPixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(dstPixelBuffer, []) }

        guard let dstY = CVPixelBufferGetBaseAddressOfPlane(dstPixelBuffer, 0)?.assumingMemoryBound(to: UInt8.self),
              let dstUV = CVPixelBufferGetBaseAddressOfPlane(dstPixelBuffer, 1)?.assumingMemoryBound(to: UInt8.self) else {
            return nil
        }

        let dstStrideY = Int32(CVPixelBufferGetBytesPerRowOfPlane(dstPixelBuffer, 0))
        let dstStrideUV = Int32(CVPixelBufferGetBytesPerRowOfPlane(dstPixelBuffer, 1))

        _ = LKRTCYUVHelper.i420(
            toNV12: i420.dataY,
            srcStrideY: i420.strideY,
            srcU: i420.dataU,
            srcStrideU: i420.strideU,
            srcV: i420.dataV,
            srcStrideV: i420.strideV,
            dstY: dstY,
            dstStrideY: dstStrideY,
            dstUV: dstUV,
            dstStrideUV: dstStrideUV,
            width: i420.width,
            height: i420.height
        )

        return dstPixelBuffer
    }

    private static func makeImmediateSampleBuffer(from pixelBuffer: CVPixelBuffer) -> CMSampleBuffer? {
        var formatDescription: CMVideoFormatDescription?
        let descStatus = CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &formatDescription
        )
        guard descStatus == noErr, let formatDescription else {
            return nil
        }

        var timing = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: CMTime(seconds: CACurrentMediaTime(), preferredTimescale: 90_000),
            decodeTimeStamp: .invalid
        )

        var sampleBufferOut: CMSampleBuffer?
        let sbStatus = CMSampleBufferCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            dataReady: true,
            makeDataReadyCallback: nil,
            refcon: nil,
            formatDescription: formatDescription,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBufferOut
        )
        guard sbStatus == noErr, let sampleBuffer = sampleBufferOut else {
            return nil
        }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(
                dict,
                Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
            )
        }

        return sampleBuffer
    }
}
