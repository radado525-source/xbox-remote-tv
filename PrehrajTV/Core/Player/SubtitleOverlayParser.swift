import Foundation

struct SubtitleCue: Sendable {
    let start: TimeInterval
    let end: TimeInterval
    let text: String
}

enum SubtitleOverlayParser {
    static func fetchAndParse(url: URL, headers: [String: String]) async -> [SubtitleCue] {
        var request = URLRequest(url: url)
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let content = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1250) else {
            return []
        }
        return parse(content: content)
    }

    static func parse(content: String) -> [SubtitleCue] {
        let normalized = content.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let blocks = normalized.components(separatedBy: "\n\n")
        var cues: [SubtitleCue] = []

        for block in blocks {
            let lines = block
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }

            guard let timeLineIndex = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let timeParts = lines[timeLineIndex].components(separatedBy: "-->")
            guard timeParts.count == 2,
                  let start = parseTimestamp(timeParts[0]),
                  let end = parseTimestamp(timeParts[1]) else { continue }

            let textLines = lines[(timeLineIndex + 1)...]
            let rawText = textLines.joined(separator: "\n")
            let cleanText = rawText.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            if !cleanText.isEmpty {
                cues.append(SubtitleCue(start: start, end: end, text: cleanText))
            }
        }
        return cues.sorted { $0.start < $1.start }
    }

    static func activeText(in cues: [SubtitleCue], at playbackTime: TimeInterval, offsetMs: Int) -> String? {
        guard !cues.isEmpty else { return nil }
        let adjusted = playbackTime - (Double(offsetMs) / 1000.0)
        // Binary search could be used; linear scan is fast for typical subtitle counts (<2500)
        return cues.first(where: { adjusted >= $0.start && adjusted <= $0.end })?.text
    }

    private static func parseTimestamp(_ raw: String) -> TimeInterval? {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: " ")
            .first
            .map(String.init)?
            .replacingOccurrences(of: ",", with: ".") ?? ""

        let parts = cleaned.split(separator: ":").compactMap { Double($0) }
        if parts.count == 3 {
            return parts[0] * 3600 + parts[1] * 60 + parts[2]
        } else if parts.count == 2 {
            return parts[0] * 60 + parts[1]
        }
        return nil
    }
}
