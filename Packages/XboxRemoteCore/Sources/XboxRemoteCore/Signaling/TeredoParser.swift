import Foundation

public struct TeredoAddress: Equatable, Sendable {
    public let ipv4Address: String
    public let udpPort: UInt16

    public init(ipv4Address: String, udpPort: UInt16) {
        self.ipv4Address = ipv4Address
        self.udpPort = udpPort
    }

    /// Parses an RFC 4380 Teredo IPv6 address (`2001:0000:...` / `2001::...`) and extracts the NAT-mapped IPv4 & UDP port.
    public static func parse(_ ipv6: String) -> TeredoAddress? {
        guard let hextets = expandIPv6ToHextets(ipv6),
              hextets.count == 8,
              hextets[0] == 0x2001,
              hextets[1] == 0x0000 else {
            return nil
        }

        let port = hextets[5] ^ 0xFFFF
        let ip1 = UInt8((hextets[6] >> 8) & 0xFF) ^ 0xFF
        let ip2 = UInt8(hextets[6] & 0xFF) ^ 0xFF
        let ip3 = UInt8((hextets[7] >> 8) & 0xFF) ^ 0xFF
        let ip4 = UInt8(hextets[7] & 0xFF) ^ 0xFF

        return TeredoAddress(
            ipv4Address: "\(ip1).\(ip2).\(ip3).\(ip4)",
            udpPort: port
        )
    }

    public static func expandIPv6ToHextets(_ address: String) -> [UInt16]? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let zoneStripped = trimmed.split(separator: "%", maxSplits: 1).first.map(String.init) ?? trimmed

        if zoneStripped.contains("::") {
            let halves = zoneStripped.components(separatedBy: "::")
            guard halves.count == 2 else { return nil }

            let leftParts = halves[0].isEmpty ? [] : halves[0].split(separator: ":").map(String.init)
            let rightParts = halves[1].isEmpty ? [] : halves[1].split(separator: ":").map(String.init)
            let missingCount = 8 - (leftParts.count + rightParts.count)
            guard missingCount >= 1 else { return nil }

            var values: [UInt16] = []
            values.reserveCapacity(8)
            for p in leftParts {
                guard let v = UInt16(p, radix: 16) else { return nil }
                values.append(v)
            }
            for _ in 0..<missingCount {
                values.append(0)
            }
            for p in rightParts {
                guard let v = UInt16(p, radix: 16) else { return nil }
                values.append(v)
            }
            return values.count == 8 ? values : nil
        } else {
            let parts = zoneStripped.split(separator: ":").map(String.init)
            guard parts.count == 8 else { return nil }
            var values: [UInt16] = []
            values.reserveCapacity(8)
            for p in parts {
                guard let v = UInt16(p, radix: 16) else { return nil }
                values.append(v)
            }
            return values
        }
    }
}

public struct SignalingICECandidate: Codable, Equatable, Sendable {
    public let candidate: String
    public let messageType: String?
    public let sdpMLineIndex: String
    public let sdpMid: String
    public let preferLan: Bool?

    public init(
        candidate: String,
        messageType: String? = "iceCandidate",
        sdpMLineIndex: String = "0",
        sdpMid: String = "0",
        preferLan: Bool? = nil
    ) {
        self.candidate = candidate
        self.messageType = messageType
        self.sdpMLineIndex = sdpMLineIndex
        self.sdpMid = sdpMid
        self.preferLan = preferLan
    }

    enum CodingKeys: String, CodingKey {
        case candidate
        case messageType
        case sdpMLineIndex
        case sdpMid
        case preferLan
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.candidate = try container.decode(String.self, forKey: .candidate)
        self.messageType = try container.decodeIfPresent(String.self, forKey: .messageType)
        if let strIdx = try? container.decode(String.self, forKey: .sdpMLineIndex) {
            self.sdpMLineIndex = strIdx
        } else if let intIdx = try? container.decode(Int.self, forKey: .sdpMLineIndex) {
            self.sdpMLineIndex = String(intIdx)
        } else {
            self.sdpMLineIndex = "0"
        }
        self.sdpMid = (try? container.decodeIfPresent(String.self, forKey: .sdpMid)) ?? "0"
        self.preferLan = try container.decodeIfPresent(Bool.self, forKey: .preferLan)
    }

    public var numericMLineIndex: Int32 {
        Int32(sdpMLineIndex) ?? 0
    }
}

public enum ICECandidateProcessor {
    public static func expandAndPrioritizeRemoteCandidates(
        _ rawCandidates: [SignalingICECandidate],
        preferIPv6: Bool = false
    ) -> [SignalingICECandidate] {
        var expanded: [SignalingICECandidate] = []

        for item in rawCandidates {
            let trimmed = item.candidate.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed == "a=end-of-candidates" {
                continue
            }
            // Skip malformed UDP candidates containing tcptype
            if trimmed.uppercased().contains("UDP") && trimmed.lowercased().contains("tcptype") {
                continue
            }

            let tokens = trimmed.split(separator: " ").map(String.init)
            if tokens.count > 5,
               tokens[4].lowercased().hasPrefix("2001:"),
               let teredo = TeredoAddress.parse(tokens[4]) {
                expanded.append(
                    SignalingICECandidate(
                        candidate: "a=candidate:10 1 UDP 1 \(teredo.ipv4Address) 9002 typ host",
                        sdpMLineIndex: item.sdpMLineIndex,
                        sdpMid: item.sdpMid
                    )
                )
                expanded.append(
                    SignalingICECandidate(
                        candidate: "a=candidate:11 1 UDP 1 \(teredo.ipv4Address) \(teredo.udpPort) typ host",
                        sdpMLineIndex: item.sdpMLineIndex,
                        sdpMid: item.sdpMid
                    )
                )
            }

            expanded.append(item)
        }

        // Prioritize private LAN IPv4 host candidates first for low-latency in-home Series S streaming,
        // unless IPv6 preference is explicitly enabled.
        let sorted = expanded.enumerated().sorted { lhs, rhs in
            let lScore = candidatePriorityScore(lhs.element.candidate, preferIPv6: preferIPv6)
            let rScore = candidatePriorityScore(rhs.element.candidate, preferIPv6: preferIPv6)
            if lScore != rScore {
                return lScore > rScore
            }
            return lhs.offset < rhs.offset
        }.map(\.element)

        var result: [SignalingICECandidate] = []
        var foundation = 1
        for item in sorted {
            if let rewritten = rewriteFoundationAndPriority(
                candidate: item.candidate,
                foundation: foundation,
                priority: foundation == 1 ? 2_130_706_431 : (2_130_706_430 - foundation)
            ) {
                let isLanFirst = foundation == 1 && isPrivateLANHostCandidate(item.candidate)
                result.append(
                    SignalingICECandidate(
                        candidate: rewritten,
                        sdpMLineIndex: item.sdpMLineIndex,
                        sdpMid: item.sdpMid,
                        preferLan: isLanFirst ? true : nil
                    )
                )
                foundation += 1
            } else {
                result.append(item)
            }
        }

        return result
    }

    public static func isPrivateLANHostCandidate(_ candidate: String) -> Bool {
        let tokens = candidate.split(separator: " ").map(String.init)
        guard tokens.count >= 8 else { return false }
        let proto = tokens[2].lowercased()
        let ip = tokens[4]
        guard proto == "udp", candidate.lowercased().contains("typ host") else {
            return false
        }
        return isRFC1918IPv4(ip)
    }

    public static func isRFC1918IPv4(_ ip: String) -> Bool {
        let octets = ip.split(separator: ".").compactMap { Int($0) }
        guard octets.count == 4, octets.allSatisfy({ (0...255).contains($0) }) else {
            return false
        }
        if octets[0] == 10 { return true }
        if octets[0] == 172 && (16...31).contains(octets[1]) { return true }
        if octets[0] == 192 && octets[1] == 168 { return true }
        return false
    }

    private static func candidatePriorityScore(_ candidate: String, preferIPv6: Bool) -> Int {
        let tokens = candidate.split(separator: " ").map(String.init)
        guard tokens.count >= 6 else { return 0 }
        let ip = tokens[4]
        let isIPv6 = ip.contains(":")
        if preferIPv6 && isIPv6 {
            return 100
        }
        if isPrivateLANHostCandidate(candidate) {
            return 90
        }
        if !isIPv6 && candidate.lowercased().contains("typ host") {
            return 70
        }
        if isIPv6 {
            return preferIPv6 ? 80 : 40
        }
        return 50
    }

    private static func rewriteFoundationAndPriority(
        candidate: String,
        foundation: Int,
        priority: Int
    ) -> String? {
        let clean = candidate.hasPrefix("a=") ? String(candidate.dropFirst(2)) : candidate
        guard clean.hasPrefix("candidate:") else { return nil }
        let body = String(clean.dropFirst("candidate:".count))
        let parts = body.split(separator: " ", maxSplits: 6, omittingEmptySubsequences: true).map(String.init)
        guard parts.count >= 7 else { return nil }
        let component = parts[1]
        let proto = parts[2]
        let ip = parts[4]
        let port = parts[5]
        let rest = parts[6]
        return "a=candidate:\(foundation) \(component) \(proto) \(priority) \(ip) \(port) \(rest)"
    }
}
