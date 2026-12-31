import Foundation
import XCTest
#if canImport(CoreVideo)
import CoreVideo
#endif
@testable import XboxRemoteCore

final class VideoAndAudioPipelineTests: XCTestCase {
    func testSDPMutatorPrioritizesH264HighProfileEnablesStereoOpusAndSetsBitrates() {
        let rawSDP = [
            "v=0",
            "o=- 4611731400430051336 2 IN IP4 127.0.0.1",
            "s=-",
            "m=audio 9 UDP/TLS/RTP/SAVPF 111 63",
            "c=IN IP4 0.0.0.0",
            "a=rtpmap:111 opus/48000/2",
            "a=fmtp:111 minptime=10;useinbandfec=1",
            "m=video 9 UDP/TLS/RTP/SAVPF 96 98 102 104",
            "c=IN IP4 0.0.0.0",
            "a=rtpmap:96 VP8/90000",
            "a=rtpmap:98 H264/90000",
            "a=fmtp:98 level-asymmetry-allowed=1;packetization-mode=1;profile-level-id=42001f",
            "a=rtpmap:102 H264/90000",
            "a=fmtp:102 level-asymmetry-allowed=1;packetization-mode=1;profile-level-id=4d002a",
            "a=rtpmap:104 rtx/90000",
            ""
        ].joined(separator: "\r\n")

        let settings = StreamingQualitySettings(
            resolution: .p1080,
            targetFPS: 60,
            maxVideoBitrateKbps: 15_000,
            maxAudioBitrateKbps: 160,
            stereoAudio: true,
            h264Profile: .high
        )

        let mutated = SDPMutator.mutateLocalOffer(sdp: rawSDP, settings: settings)

        // 1. H.264 High/Main (PT 102) must move ahead of Baseline (PT 98) and VP8 (PT 96)
        XCTAssertTrue(mutated.contains("m=video 9 UDP/TLS/RTP/SAVPF 102 98 96 104"))
        // 2. Bandwidth lines injected right after c= lines
        XCTAssertTrue(mutated.contains("b=AS:15000"))
        XCTAssertTrue(mutated.contains("b=AS:160"))
        // 3. Stereo Opus enabled
        XCTAssertTrue(mutated.contains("useinbandfec=1; stereo=1; sprop-stereo=1"))
    }

    func testCombinedVideoMetadataAndGamepadPacketEncoding() {
        let meta = VideoFrameMetadataReport(
            serverDataKey: 90_000,
            firstFramePacketArrivalTimeMs: 100,
            frameSubmittedTimeMs: 101,
            frameDecodedTimeMs: 103,
            frameRenderedTimeMs: 105,
            framePacketTimeMs: 106,
            frameDateNowMs: 106
        )
        let gp = GamepadInputState(gamepadIndex: 0, buttons: [.a])
        let encoded = InputPacketEncoder.encodeDataPacket(
            sequenceNumber: 7,
            timestampMs: 500.0,
            metadataFrames: [meta],
            gamepadFrames: [gp]
        )

        // 14 header + (1 + 28 metadata) + (1 + 23 gamepad) = 67 bytes; reportType = 1 | 2 = 3
        XCTAssertEqual(encoded.count, 67)
        XCTAssertEqual(encoded[0], 0x03)
        XCTAssertEqual(encoded[1], 0x00)
    }

    #if canImport(CoreMedia) && canImport(CoreVideo) && canImport(VideoToolbox)
    func testAppleVideoToolboxHardwareH264DecompressionSessionDecodesIDRFrame() throws {
        // ITU-T H.264 Baseline Profile Level 3.0 16x16 SPS + PPS + I_PCM IDR slice (AVCC 4-byte length prefix)
        let sps = Data([0x67, 0x42, 0xC0, 0x1E, 0xDD, 0xC4])
        let pps = Data([0x68, 0xCE, 0x38, 0x80])

        var idrNAL = Data([0x65, 0xB8, 0x48, 0x68])
        idrNAL.append(Data(repeating: 0x80, count: 256)) // 16x16 luma Y samples
        idrNAL.append(Data(repeating: 0x80, count: 128)) // 8x8 Cb + 8x8 Cr samples
        idrNAL.append(0x80) // rbsp_trailing_bits

        var avccFrame = Data()
        var lengthBE = UInt32(idrNAL.count).bigEndian
        withUnsafeBytes(of: &lengthBE) { avccFrame.append(contentsOf: $0) }
        avccFrame.append(idrNAL)

        let result = try H264HardwareDecoderProbe.validateAndDecodeAVCCFrame(
            sps: sps,
            pps: pps,
            avccIDRFrame: avccFrame
        )
        XCTAssertEqual(result.width, 16)
        XCTAssertEqual(result.height, 16)
        XCTAssertEqual(result.decodedPixelFormat, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange)
    }
    #endif

    #if canImport(AVFoundation)
    func testStereo48kHzAVAudioEnginePlaybackRendersNonSilentStereoAudio() throws {
        let params = StereoAudioSessionParameters.lowLatencyStereoTV
        XCTAssertEqual(params.sampleRateHz, 48_000)
        XCTAssertEqual(params.channels, 2)
        XCTAssertFalse(params.useVoiceProcessing)

        let result = try H264HardwareDecoderProbe.verifyStereoAudioPlayout(parameters: params, frameCount: 960)
        XCTAssertEqual(result.channels, 2)
        XCTAssertEqual(result.renderedFrames, 960)
        XCTAssertGreaterThan(result.peakAmplitude, 0.25)
    }
    #endif
}
