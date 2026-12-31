import CoreVideo
import LiveKitWebRTC
import XCTest
import XboxRemoteCore
@testable import XboxRemoteTV

final class XboxRemoteTVAppTests: XCTestCase {
    @MainActor
    func testWebRTCClientGeneratesValid1080pStereoOfferOnTVOS() async throws {
        let settings = StreamingQualitySettings(
            resolution: .p1080,
            targetFPS: 60,
            maxVideoBitrateKbps: 15_000,
            maxAudioBitrateKbps: 160,
            stereoAudio: true,
            h264Profile: .high
        )

        let rtcClient = XboxWebRTCClient(settings: settings)
        defer { rtcClient.close() }

        try rtcClient.prepareConnection()
        let offerSDP = try await rtcClient.createMutatedOffer()

        XCTAssertTrue(offerSDP.contains("m=audio"))
        XCTAssertTrue(offerSDP.contains("m=video"))
        XCTAssertTrue(offerSDP.contains("m=application")) // 4 SCTP DataChannels
        XCTAssertTrue(offerSDP.contains("H264/90000"))
        XCTAssertTrue(offerSDP.contains("b=AS:15000"))
        XCTAssertTrue(offerSDP.contains("stereo=1"))
    }

    @MainActor
    func testLowLatencyTVVideoViewEnqueuesHardwarePixelBufferImmediately() async throws {
        let videoView = LowLatencyTVVideoView(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))

        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            64,
            64,
            kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            nil,
            &pixelBuffer
        )
        XCTAssertEqual(status, kCVReturnSuccess)
        let unwrappedBuffer = try XCTUnwrap(pixelBuffer)

        let rtcBuffer = LKRTCCVPixelBuffer(pixelBuffer: unwrappedBuffer)
        let frame = LKRTCVideoFrame(buffer: rtcBuffer, rotation: ._0, timeStampNs: 1_000_000)
        videoView.renderFrame(frame)

        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(videoView.enqueuedFrameCount, 1)
    }

    func testTVOSQRCodeGeneratorCreatesNonEmptyImage() {
        let image = QRCodeImageBuilder.makeImage(from: "https://www.microsoft.com/link")
        XCTAssertNotNil(image)
        XCTAssertGreaterThan(image?.size.width ?? 0, 100)
    }

    @MainActor
    func testAppViewModelRestoresEmptySessionCleanly() async {
        let memoryStore = InMemoryTokenStore()
        let vm = AppViewModel(tokenStore: memoryStore)
        await vm.bootstrapOnAppear()
        XCTAssertFalse(vm.isCheckingSavedSession)
        XCTAssertFalse(vm.isSignedIn)
        XCTAssertNil(vm.selectedConsole)
    }
}
