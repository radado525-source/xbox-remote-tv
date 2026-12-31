import Foundation

public enum SDPMutator {
    /// Applies stereo Opus, target video/audio bitrates (`b=AS:<kbps>`), and preferred H.264 profile payload ordering.
    public static func mutateLocalOffer(
        sdp: String,
        settings: StreamingQualitySettings
    ) -> String {
        var working = sdp

        // 1. Reorder H.264 payload types so preferred profile-level-id is negotiated first while retaining fallbacks.
        working = prioritizeH264Profile(in: working, preferredProfilePrefix: settings.h264Profile.rawValue)

        // 2. Apply maximum video & audio bitrates (RFC 4566 b=AS:<kbps>).
        if settings.maxVideoBitrateKbps > 0 {
            working = applyBandwidthLimit(to: working, mediaType: "video", bitrateKbps: settings.maxVideoBitrateKbps)
        }
        if settings.maxAudioBitrateKbps > 0 {
            working = applyBandwidthLimit(to: working, mediaType: "audio", bitrateKbps: settings.maxAudioBitrateKbps)
        }

        // 3. Request true stereo 2-channel Opus audio from Xbox Series S.
        if settings.stereoAudio {
            working = enableStereoOpus(in: working)
        }

        return working
    }

    public static func enableStereoOpus(in sdp: String) -> String {
        guard sdp.contains("useinbandfec=1") else {
            return sdp
        }
        let lineEnding = sdp.contains("\r\n") ? "\r\n" : "\n"
        let lines = sdp.components(separatedBy: lineEnding)
        let updated = lines.map { line -> String in
            guard line.hasPrefix("a=fmtp:"),
                  line.contains("useinbandfec=1"),
                  !line.contains("stereo=1") else {
                return line
            }
            return line.replacingOccurrences(
                of: "useinbandfec=1",
                with: "useinbandfec=1; stereo=1; sprop-stereo=1"
            )
        }
        return updated.joined(separator: lineEnding)
    }

    public static func applyBandwidthLimit(
        to sdp: String,
        mediaType: String,
        bitrateKbps: Int
    ) -> String {
        guard bitrateKbps > 0 else { return sdp }
        let lineEnding = sdp.contains("\r\n") ? "\r\n" : "\n"
        var lines = sdp.components(separatedBy: lineEnding)

        guard let mIndex = lines.firstIndex(where: { $0.hasPrefix("m=\(mediaType) ") }) else {
            return sdp
        }

        let bLine = "b=AS:\(bitrateKbps)"
        var cursor = mIndex + 1

        while cursor < lines.count {
            let line = lines[cursor]
            if line.hasPrefix("i=") || line.hasPrefix("c=") {
                cursor += 1
                continue
            }
            if line.hasPrefix("b=AS:") || line.hasPrefix("b=TIAS:") {
                lines[cursor] = bLine
                return lines.joined(separator: lineEnding)
            }
            break
        }

        lines.insert(bLine, at: cursor)
        return lines.joined(separator: lineEnding)
    }

    public static func prioritizeH264Profile(
        in sdp: String,
        preferredProfilePrefix: String
    ) -> String {
        let lineEnding = sdp.contains("\r\n") ? "\r\n" : "\n"
        var lines = sdp.components(separatedBy: lineEnding)

        // Collect all H.264 payload types from a=rtpmap:<pt> H264/90000
        var h264PayloadTypes = Set<String>()
        for line in lines where line.hasPrefix("a=rtpmap:") {
            let rest = String(line.dropFirst("a=rtpmap:".count))
            let parts = rest.split(separator: " ", maxSplits: 1).map(String.init)
            if parts.count == 2, parts[1].uppercased().hasPrefix("H264/") {
                h264PayloadTypes.insert(parts[0])
            }
        }
        guard !h264PayloadTypes.isEmpty else { return sdp }

        // Map RTX apt=<pt> payloads so associated retransmission payloads stay valid
        var preferredPTs: [String] = []
        var secondaryH264PTs: [String] = []
        let prefixLower = preferredProfilePrefix.lowercased()

        for line in lines where line.hasPrefix("a=fmtp:") {
            let rest = String(line.dropFirst("a=fmtp:".count))
            let parts = rest.split(separator: " ", maxSplits: 1).map(String.init)
            guard parts.count == 2, h264PayloadTypes.contains(parts[0]) else { continue }
            let pt = parts[0]
            let params = parts[1].lowercased()

            if let range = params.range(of: "profile-level-id=") {
                let after = String(params[range.upperBound...])
                let profileId = after.split(separator: ";").first.map(String.init) ?? after
                if profileId.hasPrefix(prefixLower) {
                    if !preferredPTs.contains(pt) {
                        preferredPTs.append(pt)
                    }
                } else if !secondaryH264PTs.contains(pt) {
                    secondaryH264PTs.append(pt)
                }
            }
        }

        let prioritized = preferredPTs + secondaryH264PTs
        guard !prioritized.isEmpty else { return sdp }

        for idx in lines.indices where lines[idx].hasPrefix("m=video ") {
            let tokens = lines[idx].split(separator: " ").map(String.init)
            guard tokens.count > 3 else { break }
            let header = Array(tokens[0..<3])
            let existingFormats = Array(tokens[3...])

            let front = prioritized.filter { existingFormats.contains($0) }
            let remaining = existingFormats.filter { !front.contains($0) }
            lines[idx] = (header + front + remaining).joined(separator: " ")
            break
        }

        return lines.joined(separator: lineEnding)
    }
}
