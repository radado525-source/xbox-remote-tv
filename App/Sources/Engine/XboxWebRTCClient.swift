import AVFAudio
import CoreMedia
import Foundation
import LiveKitWebRTC
import UIKit
import XboxRemoteCore

public protocol XboxWebRTCClientDelegate: AnyObject {
    func webRTCClient(_ client: XboxWebRTCClient, didChangeConnectionState state: LKRTCPeerConnectionState)
    func webRTCClient(_ client: XboxWebRTCClient, didAttachVideoTrack videoTrack: LKRTCVideoTrack)
    func webRTCClient(_ client: XboxWebRTCClient, didUpdateVideoSize size: CGSize)
    func webRTCClient(_ client: XboxWebRTCClient, didReceiveVibration report: VibrationFeedbackReport)
    func webRTCClient(_ client: XboxWebRTCClient, didReceiveTitleUpdate titleHexId: String?)
    func webRTCClient(_ client: XboxWebRTCClient, didReceiveServerDisconnect reason: String?)
    func webRTCClient(_ client: XboxWebRTCClient, didUpdateStatistics snapshot: StreamStatisticsSnapshot)
    func webRTCClient(_ client: XboxWebRTCClient, didRequestChatRenegotiation offerSDP: String)
}

/// Manages the native tvOS WebRTC PeerConnection, VideoToolbox hardware H.264 decoding,
/// 48 kHz stereo AVAudioEngine playout, and the 4 Xbox SCTP data channels (`input`, `control`, `message`, `chat`).
public final class XboxWebRTCClient: NSObject {
    private static let factoryInitializer: LKRTCPeerConnectionFactory = {
        _ = LKRTCInitializeSSL()

        let fieldTrials = [
            "\(kLKRTCFieldTrialH264HighProfileKey)/\(kLKRTCFieldTrialEnabledValue)/",
            "\(kLKRTCFieldTrialFlexFec03AdvertisedKey)/\(kLKRTCFieldTrialEnabledValue)/",
            "\(kLKRTCFieldTrialFlexFec03Key)/\(kLKRTCFieldTrialEnabledValue)/"
        ].joined()
        LKRTCPeerConnectionFactory.configureFieldTrials(fieldTrials)

        let encoderFactory = LKRTCDefaultVideoEncoderFactory()
        let decoderFactory = LKRTCDefaultVideoDecoderFactory()
        let audioProcessing = LKRTCDefaultAudioProcessingModule()

        let factory = LKRTCPeerConnectionFactory(
            audioDeviceModuleType: .audioEngine,
            bypassVoiceProcessing: true,
            encoderFactory: encoderFactory,
            decoderFactory: decoderFactory,
            audioProcessingModule: audioProcessing
        )

        // Apple TV 4K has no built-in microphone; configure playout-only stereo mode without VoIP ducking.
        _ = factory.audioDeviceModule.setPlatformVoiceProcessingAllowed(false)
        factory.audioDeviceModule.isVoiceProcessingBypassed = true
        _ = factory.audioDeviceModule.setEngineAvailability(
            LKRTCAudioEngineAvailability(isInputAvailable: false, isOutputAvailable: true)
        )

        return factory
    }()

    public weak var delegate: XboxWebRTCClientDelegate?

    private let settings: StreamingQualitySettings
    private let rtcQueue = DispatchQueue(label: "com.xboxremotetv.webrtc", qos: .userInteractive)
    private let inputLock = NSLock()

    private var peerConnection: LKRTCPeerConnection?
    private var videoTrack: LKRTCVideoTrack?
    private var frameTapRenderer: VideoFrameTelemetryTap?

    private var dataChannels: [String: LKRTCDataChannel] = [:]
    private let messageHandler = MessageChannelHandler()

    private var localCandidates: [SignalingICECandidate] = []
    private var iceGatheringContinuation: CheckedContinuation<Void, Never>?

    private var inputSequenceNumber: UInt32 = 0
    private let streamStartTimeReference = CFAbsoluteTimeGetCurrent()
    private var pendingMetadataFrames: [VideoFrameMetadataReport] = []
    private var pendingGamepadFrames: [GamepadInputState] = []

    private var inputFlushTimer: DispatchSourceTimer?
    private var keyframeTimer: DispatchSourceTimer?
    private var statsTimer: DispatchSourceTimer?

    private var bitrateAccumulator = BitrateSampleAccumulator()
    private let bitrateAdapter = BitrateAdaptationEngine()
    private var currentAdaptiveBitrateKbps: Int
    private var lastPacketsLost: Int64 = 0
    private var currentVideoWidth: Int = 0
    private var currentVideoHeight: Int = 0
    private var renderedFramesWindowCount: Int = 0
    private var lastFPSWindowTimestamp: TimeInterval = CFAbsoluteTimeGetCurrent()
    private var measuredRenderFPS: Double = 0
    private var isInputActive = false
    private var isClosed = false

    public init(settings: StreamingQualitySettings) {
        self.settings = settings
        self.currentAdaptiveBitrateKbps = settings.maxVideoBitrateKbps
        super.init()
    }

    // MARK: - Audio Session Setup (tvOS Stereo 48 kHz HDMI / AirPlay / HomePod)

    public static func configureTVAudioSession() {
        let rtcAudioConfig = LKRTCAudioSessionConfiguration()
        rtcAudioConfig.category = AVAudioSession.Category.playback.rawValue
        rtcAudioConfig.mode = AVAudioSession.Mode.default.rawValue
        rtcAudioConfig.sampleRate = StereoAudioSessionParameters.lowLatencyStereoTV.sampleRateHz
        rtcAudioConfig.ioBufferDuration = StereoAudioSessionParameters.lowLatencyStereoTV.ioBufferDurationSeconds
        rtcAudioConfig.inputNumberOfChannels = 0
        rtcAudioConfig.outputNumberOfChannels = StereoAudioSessionParameters.lowLatencyStereoTV.channels

        let avSession = AVAudioSession.sharedInstance()
        try? avSession.setCategory(.playback, mode: .default, options: [])
        try? avSession.setPreferredSampleRate(48_000)
        try? avSession.setPreferredIOBufferDuration(0.005)
        try? avSession.setActive(true)

        let rtcSession = LKRTCAudioSession.sharedInstance()
        rtcSession.lockForConfiguration()
        rtcSession.ignoresPreferredAttributeConfigurationErrors = true
        try? rtcSession.setConfiguration(rtcAudioConfig, active: true)
        rtcSession.unlockForConfiguration()
    }

    // MARK: - PeerConnection & DataChannel Setup

    public func prepareConnection() throws {
        Self.configureTVAudioSession()

        let config = LKRTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        config.bundlePolicy = .maxBundle
        config.rtcpMuxPolicy = .require
        config.continualGatheringPolicy = .gatherContinually
        config.audioJitterBufferMaxPackets = 20
        config.audioJitterBufferFastAccelerate = true
        config.iceServers = [
            LKRTCIceServer(urlStrings: [
                "stun:worldaz.relay.teams.microsoft.com:3478",
                "stun:stun.l.google.com:19302",
                "stun:stun1.l.google.com:19302"
            ])
        ]

        let constraints = LKRTCMediaConstraints(
            mandatoryConstraints: nil,
            optionalConstraints: ["DtlsSrtpKeyAgreement": kLKRTCMediaConstraintsValueTrue]
        )

        guard let pc = Self.factoryInitializer.peerConnection(
            with: config,
            constraints: constraints,
            delegate: self
        ) else {
            throw XboxSignalingError.sdpAnswerMissing
        }

        self.peerConnection = pc

        // Open the 4 SCTP DataChannels required by Xbox V3;WebrtcTransport.dll before creating offer.
        openDataChannel(name: "input", subprotocol: "1.0", ordered: true, on: pc)
        openDataChannel(name: "chat", subprotocol: "chatV1", ordered: true, on: pc)
        openDataChannel(name: "control", subprotocol: ControlChannelProtocol.subprotocol, ordered: true, on: pc)
        openDataChannel(name: "message", subprotocol: MessageChannelHandler.subprotocol, ordered: true, on: pc)

        // Audio transceiver (sendrecv expected by Xbox Series S SDP parser)
        let audioInit = LKRTCRtpTransceiverInit()
        audioInit.direction = .sendRecv
        _ = pc.addTransceiver(of: .audio, init: audioInit)

        // Video transceiver (recvonly with H.264 VideoToolbox codecs prioritized)
        let videoInit = LKRTCRtpTransceiverInit()
        videoInit.direction = .recvOnly
        if let videoTransceiver = pc.addTransceiver(of: .video, init: videoInit) {
            applyH264CodecPreferences(to: videoTransceiver)
        }
    }

    private func openDataChannel(
        name: String,
        subprotocol: String,
        ordered: Bool,
        on pc: LKRTCPeerConnection
    ) {
        let dcConfig = LKRTCDataChannelConfiguration()
        dcConfig.isOrdered = ordered
        dcConfig.protocol = subprotocol

        if let channel = pc.dataChannel(forLabel: name, configuration: dcConfig) {
            channel.delegate = self
            dataChannels[name] = channel
        }
    }

    private func applyH264CodecPreferences(to transceiver: LKRTCRtpTransceiver) {
        let capabilities = Self.factoryInitializer.rtpReceiverCapabilities(forKind: kLKRTCMediaStreamTrackKindVideo)
        let preferredPrefix = settings.h264Profile.rawValue.lowercased()

        var tier1: [LKRTCRtpCodecCapability] = []
        var tier2: [LKRTCRtpCodecCapability] = []
        var tier3: [LKRTCRtpCodecCapability] = []

        for codec in capabilities.codecs {
            let mime = codec.mimeType.uppercased()
            let profileLevelId = (codec.parameters["profile-level-id"] ?? "").lowercased()
            if mime.contains("H264") {
                if profileLevelId.hasPrefix(preferredPrefix) {
                    tier1.append(codec)
                } else {
                    tier2.append(codec)
                }
            } else if mime.contains("ULPFEC") || mime.contains("FLEXFEC") || mime.contains("RTX") || mime.contains("RED") {
                tier3.append(codec)
            }
        }

        let ordered = tier1 + tier2 + tier3
        if !ordered.isEmpty {
            try? transceiver.setCodecPreferences(ordered, error: ())
        }
    }

    // MARK: - Offer / Answer / ICE Signaling

    public func createMutatedOffer(iceRestart: Bool = false) async throws -> String {
        guard let pc = peerConnection else {
            throw XboxSignalingError.sdpAnswerMissing
        }

        var mandatory: [String: String] = [
            kLKRTCMediaConstraintsOfferToReceiveAudio: kLKRTCMediaConstraintsValueTrue,
            kLKRTCMediaConstraintsOfferToReceiveVideo: kLKRTCMediaConstraintsValueTrue
        ]
        if iceRestart {
            mandatory[kLKRTCMediaConstraintsIceRestart] = kLKRTCMediaConstraintsValueTrue
        }
        let constraints = LKRTCMediaConstraints(mandatoryConstraints: mandatory, optionalConstraints: nil)

        let rawOffer: LKRTCSessionDescription = try await withCheckedThrowingContinuation { continuation in
            pc.offer(for: constraints) { sdp, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let sdp {
                    continuation.resume(returning: sdp)
                } else {
                    continuation.resume(throwing: XboxSignalingError.sdpAnswerMissing)
                }
            }
        }

        let mutatedSDP = SDPMutator.mutateLocalOffer(sdp: rawOffer.sdp, settings: settings)
        let localDesc = LKRTCSessionDescription(type: .offer, sdp: mutatedSDP)

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            pc.setLocalDescription(localDesc) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            }
        }

        return mutatedSDP
    }

    public func setRemoteAnswer(sdp: String) async throws {
        guard let pc = peerConnection else { return }
        let answer = LKRTCSessionDescription(type: .answer, sdp: sdp)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            pc.setRemoteDescription(answer) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: ())
                }
            }
        }
    }

    public func gatherLocalICECandidates(timeoutSeconds: TimeInterval = 2.5) async -> [SignalingICECandidate] {
        guard let pc = peerConnection else { return [] }
        if pc.iceGatheringState != .complete {
            await withTaskGroup(of: Void.self) { group in
                group.addTask { [weak self] in
                    await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                        guard let self else {
                            cont.resume()
                            return
                        }
                        self.rtcQueue.async {
                            if self.peerConnection?.iceGatheringState == .complete {
                                cont.resume()
                            } else {
                                self.iceGatheringContinuation = cont
                            }
                        }
                    }
                }
                group.addTask {
                    try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                }
                await group.next()
                group.cancelAll()
            }
            rtcQueue.sync {
                if let pending = iceGatheringContinuation {
                    iceGatheringContinuation = nil
                    pending.resume()
                }
            }
        }

        return rtcQueue.sync { localCandidates }
    }

    public func addRemoteICECandidates(_ candidates: [SignalingICECandidate]) async {
        guard let pc = peerConnection else { return }
        for item in candidates {
            let rtcCandidate = LKRTCIceCandidate(
                sdp: item.candidate,
                sdpMLineIndex: item.numericMLineIndex,
                sdpMid: item.sdpMid
            )
            try? await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                pc.add(rtcCandidate) { error in
                    if let error {
                        cont.resume(throwing: error)
                    } else {
                        cont.resume(returning: ())
                    }
                }
            }
        }
    }

    public func restartICE() {
        peerConnection?.restartIce()
    }

    // MARK: - Gamepad & Control Channel Operations

    public func enqueueGamepadState(_ state: GamepadInputState) {
        inputLock.lock()
        if pendingGamepadFrames.count >= 28 {
            pendingGamepadFrames.removeFirst()
        }
        pendingGamepadFrames.append(state)
        inputLock.unlock()
    }

    public func requestVideoKeyframe() {
        sendJSONString(ControlChannelProtocol.videoKeyframeRequestJSON(ifrRequested: true), onChannel: "control")
    }

    public func notifyGamepadConnectionChanged(index: Int = 0, isConnected: Bool) {
        sendJSONString(
            ControlChannelProtocol.gamepadChangedJSON(gamepadIndex: index, wasAdded: isConnected),
            onChannel: "control"
        )
    }

    // MARK: - Internal Channel Bootstrap & Timers

    private func startControlAndInputStreams() {
        guard !isInputActive, !isClosed else { return }
        isInputActive = true

        // 1. Authorize Control Channel and register controller 0
        sendJSONString(ControlChannelProtocol.authorizationRequestJSON(), onChannel: "control")
        sendJSONString(ControlChannelProtocol.gamepadChangedJSON(gamepadIndex: 0, wasAdded: false), onChannel: "control")
        rtcQueue.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.sendJSONString(
                ControlChannelProtocol.gamepadChangedJSON(gamepadIndex: 0, wasAdded: true),
                onChannel: "control"
            )
        }

        // 2. Send initial ClientMetadata (maxTouchPoints = 0 on Apple TV 4K)
        let nowMs = monotonicTimeMs()
        let clientMeta = InputPacketEncoder.encodeClientMetadata(
            sequenceNumber: 0,
            timestampMs: nowMs,
            maxTouchPoints: 0
        )
        sendBinaryData(clientMeta, onChannel: "input")

        // 3. High-frequency input & frame-metadata flush loop
        let pollHz = max(60, min(250, settings.controllerPollingHz))
        let intervalNs = UInt64(1_000_000_000 / pollHz)
        let inputTimer = DispatchSource.makeTimerSource(queue: rtcQueue)
        inputTimer.schedule(deadline: .now() + .milliseconds(8), repeating: .nanoseconds(Int(intervalNs)), leeway: .milliseconds(1))
        inputTimer.setEventHandler { [weak self] in
            self?.flushInputAndMetadataQueue()
        }
        inputTimer.resume()
        self.inputFlushTimer = inputTimer

        // 4. Periodic keyframe safety refresh & 1 Hz WebRTC statistics loop
        let kfTimer = DispatchSource.makeTimerSource(queue: rtcQueue)
        kfTimer.schedule(deadline: .now() + .seconds(5), repeating: .seconds(5))
        kfTimer.setEventHandler { [weak self] in
            self?.requestVideoKeyframe()
        }
        kfTimer.resume()
        self.keyframeTimer = kfTimer

        let stTimer = DispatchSource.makeTimerSource(queue: rtcQueue)
        stTimer.schedule(deadline: .now() + .seconds(1), repeating: .seconds(1))
        stTimer.setEventHandler { [weak self] in
            self?.collectStatistics()
        }
        stTimer.resume()
        self.statsTimer = stTimer
    }

    private func flushInputAndMetadataQueue() {
        guard !isClosed,
              let inputChannel = dataChannels["input"],
              inputChannel.readyState == .open else {
            return
        }

        inputLock.lock()
        let metadataBatch = pendingMetadataFrames
        let gamepadBatch = pendingGamepadFrames
        pendingMetadataFrames.removeAll(keepingCapacity: true)
        pendingGamepadFrames.removeAll(keepingCapacity: true)
        inputLock.unlock()

        guard !metadataBatch.isEmpty || !gamepadBatch.isEmpty else {
            return
        }

        inputSequenceNumber &+= 1
        let packet = InputPacketEncoder.encodeDataPacket(
            sequenceNumber: inputSequenceNumber,
            timestampMs: monotonicTimeMs(),
            metadataFrames: metadataBatch,
            gamepadFrames: gamepadBatch
        )
        let buffer = LKRTCDataBuffer(data: packet, isBinary: true)
        _ = inputChannel.sendData(buffer)
    }

    fileprivate func recordRenderedVideoFrame(width: Int32, height: Int32, rtpTimestamp: Int32) {
        let nowMs = UInt32(clamping: Int64(monotonicTimeMs()))
        let report = VideoFrameMetadataReport(
            serverDataKey: UInt32(bitPattern: rtpTimestamp),
            firstFramePacketArrivalTimeMs: nowMs,
            frameSubmittedTimeMs: nowMs,
            frameDecodedTimeMs: nowMs,
            frameRenderedTimeMs: nowMs,
            framePacketTimeMs: nowMs,
            frameDateNowMs: nowMs
        )

        inputLock.lock()
        if pendingMetadataFrames.count >= 28 {
            pendingMetadataFrames.removeFirst()
        }
        pendingMetadataFrames.append(report)
        renderedFramesWindowCount += 1
        let sizeChanged = (Int(width) != currentVideoWidth || Int(height) != currentVideoHeight)
        currentVideoWidth = Int(width)
        currentVideoHeight = Int(height)
        inputLock.unlock()

        if sizeChanged && width > 0 && height > 0 {
            let newSize = CGSize(width: Int(width), height: Int(height))
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.delegate?.webRTCClient(self, didUpdateVideoSize: newSize)
            }
        }
    }

    // MARK: - WebRTC Statistics & Adaptive Bitrate

    private func collectStatistics() {
        guard let pc = peerConnection, !isClosed else { return }

        pc.statistics { [weak self] report in
            guard let self, !self.isClosed else { return }

            let now = CFAbsoluteTimeGetCurrent()
            var videoBytes: UInt64 = 0
            var audioBytes: UInt64 = 0
            var packetsLost: Int64 = 0
            var packetsReceived: Int64 = 0
            var framesDecoded: Int64 = 0
            var framesDropped: Int64 = 0
            var jitterSeconds: Double = 0
            var rttSeconds: Double = 0
            var statsFPS: Double = 0
            var videoCodecName = "H264"
            var audioCodecName = "opus"
            var codecMap: [String: String] = [:]

            for (_, stat) in report.statistics {
                if stat.type == "codec",
                   let mime = stat.values["mimeType"] as? String {
                    codecMap[stat.id] = mime.components(separatedBy: "/").last ?? mime
                }
            }

            for (_, stat) in report.statistics {
                let values = stat.values
                if stat.type == "inbound-rtp" {
                    let kind = (values["kind"] as? String) ?? (values["mediaType"] as? String) ?? ""
                    if kind == "video" {
                        videoBytes = (values["bytesReceived"] as? NSNumber)?.uint64Value ?? videoBytes
                        packetsLost = (values["packetsLost"] as? NSNumber)?.int64Value ?? packetsLost
                        packetsReceived = (values["packetsReceived"] as? NSNumber)?.int64Value ?? packetsReceived
                        framesDecoded = (values["framesDecoded"] as? NSNumber)?.int64Value ?? framesDecoded
                        framesDropped = (values["framesDropped"] as? NSNumber)?.int64Value ?? framesDropped
                        jitterSeconds = (values["jitter"] as? NSNumber)?.doubleValue ?? jitterSeconds
                        statsFPS = (values["framesPerSecond"] as? NSNumber)?.doubleValue ?? statsFPS
                        if let codecId = values["codecId"] as? String, let resolved = codecMap[codecId] {
                            videoCodecName = resolved
                        }
                    } else if kind == "audio" {
                        audioBytes = (values["bytesReceived"] as? NSNumber)?.uint64Value ?? audioBytes
                        if let codecId = values["codecId"] as? String, let resolved = codecMap[codecId] {
                            audioCodecName = resolved
                        }
                    }
                } else if stat.type == "candidate-pair" {
                    let state = (values["state"] as? String) ?? ""
                    let nominated = (values["nominated"] as? NSNumber)?.boolValue ?? false
                    if state == "succeeded" && nominated,
                       let rtt = (values["currentRoundTripTime"] as? NSNumber)?.doubleValue {
                        rttSeconds = rtt
                    }
                }
            }

            self.rtcQueue.async {
                let (vKbps, aKbps) = self.bitrateAccumulator.update(
                    videoBytesReceived: videoBytes,
                    audioBytesReceived: audioBytes,
                    timestampSeconds: now
                )

                self.inputLock.lock()
                let elapsed = max(0.2, now - self.lastFPSWindowTimestamp)
                self.measuredRenderFPS = Double(self.renderedFramesWindowCount) / elapsed
                self.renderedFramesWindowCount = 0
                self.lastFPSWindowTimestamp = now
                let width = self.currentVideoWidth
                let height = self.currentVideoHeight
                let fallbackFPS = self.measuredRenderFPS
                self.inputLock.unlock()

                let snapshot = StreamStatisticsSnapshot(
                    frameWidth: width,
                    frameHeight: height,
                    framesPerSecond: statsFPS > 0 ? statsFPS : fallbackFPS,
                    videoBitrateKbps: vKbps,
                    audioBitrateKbps: aKbps,
                    roundTripTimeMs: rttSeconds * 1_000.0,
                    jitterMs: jitterSeconds * 1_000.0,
                    packetsLost: packetsLost,
                    packetsReceived: packetsReceived,
                    framesDecoded: framesDecoded,
                    framesDropped: framesDropped,
                    videoCodec: videoCodecName,
                    audioCodec: audioCodecName,
                    controllerPollRateHz: self.settings.controllerPollingHz
                )

                if self.settings.automaticBitrate {
                    let (recommendedKbps, needsKeyframe) = self.bitrateAdapter.evaluate(
                        currentTargetKbps: self.currentAdaptiveBitrateKbps,
                        stats: snapshot,
                        previousPacketsLost: self.lastPacketsLost
                    )
                    if recommendedKbps != self.currentAdaptiveBitrateKbps {
                        self.currentAdaptiveBitrateKbps = recommendedKbps
                        _ = self.peerConnection?.setBweMinBitrateBps(
                            NSNumber(value: 2_000_000),
                            currentBitrateBps: NSNumber(value: recommendedKbps * 1_000),
                            maxBitrateBps: NSNumber(value: recommendedKbps * 1_000)
                        )
                    }
                    if needsKeyframe {
                        self.requestVideoKeyframe()
                    }
                }
                self.lastPacketsLost = packetsLost

                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.delegate?.webRTCClient(self, didUpdateStatistics: snapshot)
                }
            }
        }
    }

    // MARK: - Helpers & Teardown

    private func sendJSONString(_ json: String, onChannel name: String) {
        guard let channel = dataChannels[name], channel.readyState == .open else { return }
        let buffer = LKRTCDataBuffer(data: Data(json.utf8), isBinary: true)
        _ = channel.sendData(buffer)
    }

    private func sendBinaryData(_ data: Data, onChannel name: String) {
        guard let channel = dataChannels[name], channel.readyState == .open else { return }
        let buffer = LKRTCDataBuffer(data: data, isBinary: true)
        _ = channel.sendData(buffer)
    }

    private func monotonicTimeMs() -> Double {
        (CFAbsoluteTimeGetCurrent() - streamStartTimeReference) * 1_000.0
    }

    public func close() {
        isClosed = true
        isInputActive = false

        inputFlushTimer?.cancel()
        inputFlushTimer = nil
        keyframeTimer?.cancel()
        keyframeTimer = nil
        statsTimer?.cancel()
        statsTimer = nil

        if let tap = frameTapRenderer, let vt = videoTrack {
            vt.remove(tap)
        }
        frameTapRenderer = nil
        videoTrack = nil

        for (_, dc) in dataChannels {
            dc.delegate = nil
            dc.close()
        }
        dataChannels.removeAll()
        messageHandler.reset()

        let pcToClose = peerConnection
        peerConnection = nil
        pcToClose?.delegate = nil
        DispatchQueue.global(qos: .utility).async {
            pcToClose?.close()
        }
    }
}

// MARK: - LKRTCPeerConnectionDelegate

extension XboxWebRTCClient: LKRTCPeerConnectionDelegate {
    public func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange stateChanged: LKRTCSignalingState) {}

    public func peerConnection(_ peerConnection: LKRTCPeerConnection, didAdd stream: LKRTCMediaStream) {
        if let firstVideo = stream.videoTracks.first {
            attachIncomingVideoTrack(firstVideo)
        }
    }

    public func peerConnection(_ peerConnection: LKRTCPeerConnection, didRemove stream: LKRTCMediaStream) {}

    public func peerConnectionShouldNegotiate(_ peerConnection: LKRTCPeerConnection) {}

    public func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange newState: LKRTCIceConnectionState) {}

    public func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange newState: LKRTCIceGatheringState) {
        if newState == .complete {
            rtcQueue.async { [weak self] in
                if let cont = self?.iceGatheringContinuation {
                    self?.iceGatheringContinuation = nil
                    cont.resume()
                }
            }
        }
    }

    public func peerConnection(_ peerConnection: LKRTCPeerConnection, didGenerate candidate: LKRTCIceCandidate) {
        let wrapped = SignalingICECandidate(
            candidate: candidate.sdp,
            sdpMLineIndex: String(candidate.sdpMLineIndex),
            sdpMid: candidate.sdpMid ?? "0"
        )
        rtcQueue.async { [weak self] in
            self?.localCandidates.append(wrapped)
        }
    }

    public func peerConnection(_ peerConnection: LKRTCPeerConnection, didRemove candidates: [LKRTCIceCandidate]) {}

    public func peerConnection(_ peerConnection: LKRTCPeerConnection, didOpen dataChannel: LKRTCDataChannel) {
        dataChannel.delegate = self
        dataChannels[dataChannel.label] = dataChannel
    }

    public func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange newState: LKRTCPeerConnectionState) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.delegate?.webRTCClient(self, didChangeConnectionState: newState)
        }
    }

    public func peerConnection(
        _ peerConnection: LKRTCPeerConnection,
        didAdd rtpReceiver: LKRTCRtpReceiver,
        streams mediaStreams: [LKRTCMediaStream]
    ) {
        if let track = rtpReceiver.track as? LKRTCVideoTrack {
            attachIncomingVideoTrack(track)
        } else if let audioTrack = rtpReceiver.track as? LKRTCAudioTrack {
            audioTrack.isEnabled = true
        }
    }

    private func attachIncomingVideoTrack(_ track: LKRTCVideoTrack) {
        guard videoTrack !== track else { return }
        if let oldTap = frameTapRenderer, let oldTrack = videoTrack {
            oldTrack.remove(oldTap)
        }

        track.isEnabled = true
        track.shouldReceive = true
        self.videoTrack = track

        let tap = VideoFrameTelemetryTap { [weak self] width, height, rtpTs in
            self?.recordRenderedVideoFrame(width: width, height: height, rtpTimestamp: rtpTs)
        }
        self.frameTapRenderer = tap
        track.add(tap)

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.delegate?.webRTCClient(self, didAttachVideoTrack: track)
        }
    }
}

// MARK: - LKRTCDataChannelDelegate

extension XboxWebRTCClient: LKRTCDataChannelDelegate {
    public func dataChannelDidChangeState(_ dataChannel: LKRTCDataChannel) {
        if dataChannel.label == "message", dataChannel.readyState == .open {
            let handshake = messageHandler.buildHandshakeJSON()
            sendJSONString(handshake, onChannel: "message")
        }
    }

    public func dataChannel(_ dataChannel: LKRTCDataChannel, didReceiveMessageWith buffer: LKRTCDataBuffer) {
        switch dataChannel.label {
        case "message":
            let event = messageHandler.handleIncomingData(buffer.data, resolution: settings.resolution)
            handleMessageChannelEvent(event)

        case "input":
            if let decoded = InputPacketEncoder.decodeIncomingReport(buffer.data) {
                switch decoded {
                case .vibration(let rumble):
                    DispatchQueue.main.async { [weak self] in
                        guard let self else { return }
                        self.delegate?.webRTCClient(self, didReceiveVibration: rumble)
                    }
                case .serverMetadata(let dims):
                    inputLock.lock()
                    currentVideoWidth = Int(dims.width)
                    currentVideoHeight = Int(dims.height)
                    inputLock.unlock()
                case .unknown:
                    break
                }
            }

        default:
            break
        }
    }

    private func handleMessageChannelEvent(_ event: MessageChannelEvent) {
        switch event {
        case .handshakeAcknowledged(let outboundMessages):
            rtcQueue.async { [weak self] in
                self?.startControlAndInputStreams()
                for msg in outboundMessages {
                    self?.sendJSONString(msg, onChannel: "message")
                }
            }

        case .serverInitiatedDisconnect(let replyJSON, let reason):
            sendJSONString(replyJSON, onChannel: "message")
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.delegate?.webRTCClient(self, didReceiveServerDisconnect: reason)
            }

        case .titleInfoUpdated(let titleHexId):
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.delegate?.webRTCClient(self, didReceiveTitleUpdate: titleHexId)
            }

        case .dialogRequested(_, _, _, let autoAckJSON):
            sendJSONString(autoAckJSON, onChannel: "message")

        case .responseJSON(let json):
            sendJSONString(json, onChannel: "message")

        case .ignored:
            break
        }
    }
}

// MARK: - Lightweight LKRTCVideoRenderer Tap for Frame Telemetry

private final class VideoFrameTelemetryTap: NSObject, LKRTCVideoRenderer {
    private let onFrame: (Int32, Int32, Int32) -> Void

    init(onFrame: @escaping (Int32, Int32, Int32) -> Void) {
        self.onFrame = onFrame
    }

    func setSize(_ size: CGSize) {}

    func renderFrame(_ frame: LKRTCVideoFrame?) {
        guard let frame else { return }
        onFrame(frame.width, frame.height, frame.timeStamp)
    }
}
