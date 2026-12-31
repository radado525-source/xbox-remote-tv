import Foundation

public enum ControlChannelProtocol {
    public static let channelName = "control"
    public static let subprotocol = "controlV1"
    public static let defaultAccessKey = "4BDB3609-C1F1-4195-9B37-FEFF45DA8B8E"

    public static func authorizationRequestJSON(accessKey: String = defaultAccessKey) -> String {
        encodeJSON([
            "message": "authorizationRequest",
            "accessKey": accessKey
        ])
    }

    public static func gamepadChangedJSON(gamepadIndex: Int = 0, wasAdded: Bool) -> String {
        encodeJSON([
            "message": "gamepadChanged",
            "gamepadIndex": gamepadIndex,
            "wasAdded": wasAdded
        ])
    }

    public static func videoKeyframeRequestJSON(ifrRequested: Bool = true) -> String {
        encodeJSON([
            "message": "videoKeyframeRequested",
            "ifrRequested": ifrRequested
        ])
    }

    private static func encodeJSON(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }
}

public struct MessageChannelEnvelope: Codable, Equatable, Sendable {
    public let type: String
    public let version: String?
    public let id: String?
    public let target: String?
    public let content: String?
    public let cv: String?

    public init(
        type: String,
        version: String? = nil,
        id: String? = nil,
        target: String? = nil,
        content: String? = nil,
        cv: String? = nil
    ) {
        self.type = type
        self.version = version
        self.id = id
        self.target = target
        self.content = content
        self.cv = cv
    }
}

public enum MessageChannelEvent: Equatable, Sendable {
    case handshakeAcknowledged(outboundConfigMessages: [String])
    case serverInitiatedDisconnect(replyJSON: String, reason: String?)
    case titleInfoUpdated(titleHexId: String?)
    case dialogRequested(id: String, title: String, body: String, autoAckJSON: String)
    case responseJSON(String)
    case ignored
}

public final class MessageChannelHandler: @unchecked Sendable {
    public static let channelName = "message"
    public static let subprotocol = "messageV1"
    public static let handshakeVersion = "messageV1"

    private let lock = NSLock()
    private let cvPrefix: String
    private let clientInstallId: String
    private var cvCounter: Int = 0
    private(set) public var isHandshakeReady: Bool = false

    public init(
        clientInstallId: String = UUID().uuidString.lowercased(),
        cvPrefix: String = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    ) {
        self.clientInstallId = clientInstallId
        self.cvPrefix = cvPrefix
    }

    public func buildHandshakeJSON() -> String {
        lock.lock()
        defer { lock.unlock() }

        let cv = nextCVLocked()
        return encodeEnvelope(
            MessageChannelEnvelope(
                type: "Handshake",
                version: Self.handshakeVersion,
                id: UUID().uuidString.lowercased(),
                cv: cv
            )
        )
    }

    public func handleIncomingData(_ rawData: Data, resolution: StreamResolutionPreset = .p1080) -> MessageChannelEvent {
        let cleanedString = (String(data: rawData, encoding: .utf8) ?? "")
            .replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let jsonData = cleanedString.data(using: .utf8),
              let envelope = try? JSONDecoder().decode(MessageChannelEnvelope.self, from: jsonData) else {
            return .ignored
        }

        lock.lock()
        defer { lock.unlock() }

        switch envelope.type {
        case "HandshakeAck":
            guard envelope.version == Self.handshakeVersion, !isHandshakeReady else {
                return .ignored
            }
            isHandshakeReady = true
            let bootstrap = buildBootstrapConfigurationLocked(resolution: resolution)
            return .handshakeAcknowledged(outboundConfigMessages: bootstrap)

        case "TransactionStart", "Message":
            return handleTargetLocked(envelope)

        default:
            return .ignored
        }
    }

    public func reset() {
        lock.lock()
        defer { lock.unlock() }
        isHandshakeReady = false
        cvCounter = 0
    }

    private func buildBootstrapConfigurationLocked(resolution: StreamResolutionPreset) -> [String] {
        var outbound: [String] = []

        outbound.append(buildMessageLocked(
            target: "/streaming/systemUi/configuration",
            payload: [
                "version": [0, 2, 0],
                "systemUis": [10, 19, 31, 27, 32]
            ]
        ))
        outbound.append(buildMessageLocked(
            target: "/streaming/properties/clientappinstallidchanged",
            payload: ["clientAppInstallId": clientInstallId]
        ))
        outbound.append(buildMessageLocked(
            target: "/streaming/characteristics/orientationchanged",
            payload: ["orientation": 0]
        ))
        outbound.append(buildMessageLocked(
            target: "/streaming/characteristics/touchinputenabledchanged",
            payload: ["touchInputEnabled": false]
        ))
        outbound.append(buildMessageLocked(
            target: "/streaming/characteristics/clientdevicecapabilities",
            payload: [:]
        ))
        outbound.append(buildMessageLocked(
            target: "/streaming/characteristics/dimensionschanged",
            payload: [
                "horizontal": resolution.width,
                "vertical": resolution.height,
                "preferredWidth": resolution.width,
                "preferredHeight": resolution.height,
                "safeAreaLeft": 0,
                "safeAreaTop": 0,
                "safeAreaRight": resolution.width,
                "safeAreaBottom": resolution.height,
                "supportsCustomResolution": true
            ]
        ))

        return outbound
    }

    private func handleTargetLocked(_ envelope: MessageChannelEnvelope) -> MessageChannelEvent {
        let target = envelope.target ?? ""
        let txId = envelope.id ?? UUID().uuidString.lowercased()
        let nextCv = incrementCVLocked(envelope.cv)
        let isTransaction = envelope.type == "TransactionStart"

        if target == "/streaming/sessionLifetimeManagement/serverInitiatedDisconnect" {
            let reply = encodeEnvelope(
                MessageChannelEnvelope(
                    type: "TransactionComplete",
                    id: txId,
                    content: "\"\"",
                    cv: nextCv
                )
            )
            return .serverInitiatedDisconnect(replyJSON: reply, reason: envelope.content)
        }

        if target.contains("/titleinfo") {
            var titleHex: String?
            if let contentStr = envelope.content,
               let contentData = contentStr.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: contentData) as? [String: Any] {
                titleHex = obj["titleid"] as? String
            }
            return .titleInfoUpdated(titleHexId: titleHex)
        }

        if target.hasPrefix("/streaming/touchcontrols") {
            if isTransaction {
                let cancel = encodeEnvelope(
                    MessageChannelEnvelope(
                        type: "ReceiverCancel",
                        id: txId,
                        cv: nextCv
                    )
                )
                return .responseJSON(cancel)
            }
            return .ignored
        }

        if target == "/streaming/systemUi/messages/ShowMessageDialog" {
            var title = "Xbox System Message"
            var body = ""
            if let contentStr = envelope.content,
               let contentData = contentStr.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: contentData) as? [String: Any] {
                title = (obj["TitleText"] as? String) ?? title
                body = (obj["ContentText"] as? String) ?? ""
            }
            let ack = encodeEnvelope(
                MessageChannelEnvelope(
                    type: "TransactionComplete",
                    id: txId,
                    content: "{\"Result\":0}",
                    cv: nextCv
                )
            )
            return .dialogRequested(id: txId, title: title, body: body, autoAckJSON: ack)
        }

        if isTransaction {
            let unhandled = encodeEnvelope(
                MessageChannelEnvelope(
                    type: "Unhandled",
                    id: txId,
                    target: target,
                    cv: nextCv
                )
            )
            return .responseJSON(unhandled)
        }

        return .ignored
    }

    private func buildMessageLocked(target: String, payload: [String: Any]) -> String {
        let contentData = (try? JSONSerialization.data(withJSONObject: payload)) ?? Data("{}".utf8)
        let contentStr = String(data: contentData, encoding: .utf8) ?? "{}"
        return encodeEnvelope(
            MessageChannelEnvelope(
                type: "Message",
                id: UUID().uuidString.lowercased(),
                target: target,
                content: contentStr,
                cv: nextCVLocked()
            )
        )
    }

    private func nextCVLocked() -> String {
        cvCounter += 1
        return "\(cvPrefix).\(cvCounter)"
    }

    private func incrementCVLocked(_ incoming: String?) -> String {
        guard let incoming, !incoming.isEmpty else {
            return nextCVLocked()
        }
        var parts = incoming.split(separator: ".").map(String.init)
        if let last = parts.last, let num = Int(last) {
            parts[parts.count - 1] = String(num + 1)
            return parts.joined(separator: ".")
        }
        return "\(incoming).1"
    }

    private func encodeEnvelope(_ env: MessageChannelEnvelope) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        guard let data = try? encoder.encode(env),
              let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }
}
