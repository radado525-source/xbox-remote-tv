import Foundation

public protocol HTTPClientProtocol: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public final class URLSessionHTTPClient: HTTPClientProtocol, @unchecked Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw XboxNetworkError.invalidResponse
        }
        return (data, httpResponse)
    }
}

public enum XboxNetworkError: LocalizedError, Equatable, Sendable {
    case invalidURL(String)
    case invalidResponse
    case httpError(statusCode: Int, body: String)
    case decodingFailed(String)
    case unauthorized(String)
    case timeout(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let url):
            return "Invalid URL: \(url)"
        case .invalidResponse:
            return "Received a non-HTTP network response."
        case .httpError(let statusCode, let body):
            let trimmed = body.prefix(240)
            return "HTTP \(statusCode): \(trimmed)"
        case .decodingFailed(let detail):
            return "Failed to decode server response: \(detail)"
        case .unauthorized(let detail):
            return "Authentication expired or unauthorized: \(detail)"
        case .timeout(let operation):
            return "Timed out waiting for \(operation)."
        }
    }
}

public enum FormURLEncoder {
    public static func encode(_ parameters: [(String, String)]) -> Data {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        let query = parameters.map { key, value in
            let encodedKey = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let encodedValue = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(encodedKey)=\(encodedValue)"
        }.joined(separator: "&")
        return Data(query.utf8)
    }
}
