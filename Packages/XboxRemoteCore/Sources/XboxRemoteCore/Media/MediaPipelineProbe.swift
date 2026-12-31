import Foundation
#if canImport(CoreMedia) && canImport(CoreVideo) && canImport(VideoToolbox)
import CoreMedia
import CoreVideo
import VideoToolbox
#endif
#if canImport(AVFoundation)
import AVFoundation
#endif

public struct StereoAudioSessionParameters: Equatable, Sendable {
    public let sampleRateHz: Double
    public let channels: Int
    public let ioBufferDurationSeconds: TimeInterval
    public let useVoiceProcessing: Bool

    public init(
        sampleRateHz: Double = 48_000,
        channels: Int = 2,
        ioBufferDurationSeconds: TimeInterval = 0.005,
        useVoiceProcessing: Bool = false
    ) {
        self.sampleRateHz = sampleRateHz
        self.channels = channels
        self.ioBufferDurationSeconds = ioBufferDurationSeconds
        self.useVoiceProcessing = useVoiceProcessing
    }

    public static let lowLatencyStereoTV = StereoAudioSessionParameters()
}

public enum H264HardwareDecoderProbe {
    #if canImport(CoreMedia) && canImport(CoreVideo) && canImport(VideoToolbox)
    /// Creates a `CMVideoFormatDescription` and `VTDecompressionSession` from H.264 SPS & PPS NAL units,
    /// and optionally decodes a length-prefixed AVCC IDR NAL frame into a `CVPixelBuffer`.
    public static func validateAndDecodeAVCCFrame(
        sps: Data,
        pps: Data,
        avccIDRFrame: Data? = nil
    ) throws -> (width: Int32, height: Int32, decodedPixelFormat: OSType?) {
        var formatDescOut: CMFormatDescription?

        let status: OSStatus = sps.withUnsafeBytes { spsRaw in
            pps.withUnsafeBytes { ppsRaw in
                guard let spsPtr = spsRaw.bindMemory(to: UInt8.self).baseAddress,
                      let ppsPtr = ppsRaw.bindMemory(to: UInt8.self).baseAddress else {
                    return kCMFormatDescriptionError_InvalidParameter
                }
                let pointers: [UnsafePointer<UInt8>] = [spsPtr, ppsPtr]
                let sizes: [Int] = [sps.count, pps.count]
                return pointers.withUnsafeBufferPointer { ptrBuf in
                    sizes.withUnsafeBufferPointer { sizeBuf in
                        CMVideoFormatDescriptionCreateFromH264ParameterSets(
                            allocator: kCFAllocatorDefault,
                            parameterSetCount: 2,
                            parameterSetPointers: ptrBuf.baseAddress!,
                            parameterSetSizes: sizeBuf.baseAddress!,
                            nalUnitHeaderLength: 4,
                            formatDescriptionOut: &formatDescOut
                        )
                    }
                }
            }
        }

        guard status == noErr, let formatDescription = formatDescOut else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: [
                NSLocalizedDescriptionKey: "CMVideoFormatDescriptionCreateFromH264ParameterSets failed (\(status))"
            ])
        }

        let dimensions = CMVideoFormatDescriptionGetDimensions(formatDescription)

        let attrs: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelBufferMetalCompatibilityKey: true
        ]

        var sessionOut: VTDecompressionSession?
        let vtStatus = VTDecompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            formatDescription: formatDescription,
            decoderSpecification: nil,
            imageBufferAttributes: attrs as CFDictionary,
            outputCallback: nil,
            decompressionSessionOut: &sessionOut
        )

        guard vtStatus == noErr, let session = sessionOut else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(vtStatus), userInfo: [
                NSLocalizedDescriptionKey: "VTDecompressionSessionCreate failed (\(vtStatus))"
            ])
        }
        defer {
            VTDecompressionSessionInvalidate(session)
        }

        guard let frameData = avccIDRFrame, !frameData.isEmpty else {
            return (dimensions.width, dimensions.height, nil)
        }

        var blockBufferOut: CMBlockBuffer?
        let memCopy = UnsafeMutablePointer<UInt8>.allocate(capacity: frameData.count)
        frameData.copyBytes(to: memCopy, count: frameData.count)

        let bbStatus = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: memCopy,
            blockLength: frameData.count,
            blockAllocator: kCFAllocatorMalloc,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: frameData.count,
            flags: 0,
            blockBufferOut: &blockBufferOut
        )
        // Note: if CMBlockBufferCreateWithMemoryBlock failed, free memCopy manually
        if bbStatus != kCMBlockBufferNoErr {
            memCopy.deallocate()
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(bbStatus))
        }

        var sampleBufferOut: CMSampleBuffer?
        var sampleSize = frameData.count
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 60),
            presentationTimeStamp: .zero,
            decodeTimeStamp: .invalid
        )

        let sbStatus = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBufferOut,
            formatDescription: formatDescription,
            sampleCount: 1,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &sampleSize,
            sampleBufferOut: &sampleBufferOut
        )

        guard sbStatus == noErr, let sampleBuffer = sampleBufferOut else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(sbStatus))
        }

        final class Box: @unchecked Sendable {
            var pixelFormat: OSType?
            var decodeStatus: OSStatus = noErr
        }
        let box = Box()

        var infoFlags = VTDecodeInfoFlags()
        let decodeErr = VTDecompressionSessionDecodeFrame(
            session,
            sampleBuffer: sampleBuffer,
            flags: [],
            infoFlagsOut: &infoFlags
        ) { status, _, imageBuffer, _, _ in
            box.decodeStatus = status
            if let imageBuffer {
                box.pixelFormat = CVPixelBufferGetPixelFormatType(imageBuffer)
            }
        }

        if decodeErr == noErr {
            VTDecompressionSessionWaitForAsynchronousFrames(session)
        }

        guard decodeErr == noErr, box.decodeStatus == noErr else {
            let code = decodeErr != noErr ? decodeErr : box.decodeStatus
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(code))
        }

        return (dimensions.width, dimensions.height, box.pixelFormat)
    }
    #endif

    #if canImport(AVFoundation)
    /// Renders a stereo 48 kHz PCM audio buffer offline through `AVAudioEngine` + `AVAudioPlayerNode`
    /// to verify stereo channel layout, sample rate, and non-silent audio output.
    public static func verifyStereoAudioPlayout(
        parameters: StereoAudioSessionParameters = .lowLatencyStereoTV,
        frameCount: AVAudioFrameCount = 960
    ) throws -> (renderedFrames: AVAudioFrameCount, peakAmplitude: Float, channels: AVAudioChannelCount) {
        guard let format = AVAudioFormat(
            standardFormatWithSampleRate: parameters.sampleRateHz,
            channels: AVAudioChannelCount(parameters.channels)
        ) else {
            throw NSError(domain: "XboxAudioProbe", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "Unable to create stereo 48 kHz AVAudioFormat."
            ])
        }

        let engine = AVAudioEngine()
        let playerNode = AVAudioPlayerNode()
        engine.attach(playerNode)
        engine.connect(playerNode, to: engine.mainMixerNode, format: format)

        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: frameCount)
        try engine.start()
        defer { engine.stop() }

        guard let inputBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let outputBuffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: frameCount) else {
            throw NSError(domain: "XboxAudioProbe", code: -2)
        }

        inputBuffer.frameLength = frameCount
        if let channelData = inputBuffer.floatChannelData {
            for frame in 0..<Int(frameCount) {
                let phase = (2.0 * Double.pi * 440.0 * Double(frame)) / parameters.sampleRateHz
                let sample = Float(sin(phase) * 0.5)
                channelData[0][frame] = sample
                if parameters.channels > 1 {
                    channelData[1][frame] = sample * 0.8
                }
            }
        }

        playerNode.scheduleBuffer(inputBuffer, at: nil, options: [], completionHandler: nil)
        playerNode.play()

        let status = try engine.renderOffline(frameCount, to: outputBuffer)
        guard status == .success else {
            throw NSError(domain: "XboxAudioProbe", code: -3, userInfo: [
                NSLocalizedDescriptionKey: "AVAudioEngine offline render returned \(status.rawValue)."
            ])
        }

        var peak: Float = 0
        if let outChannels = outputBuffer.floatChannelData {
            for ch in 0..<Int(outputBuffer.format.channelCount) {
                for i in 0..<Int(outputBuffer.frameLength) {
                    peak = max(peak, abs(outChannels[ch][i]))
                }
            }
        }

        return (outputBuffer.frameLength, peak, outputBuffer.format.channelCount)
    }
    #endif
}
