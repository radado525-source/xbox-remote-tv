import Foundation
import XCTest
@testable import XboxRemoteCore

final class MockHTTPClient: HTTPClientProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (Data, HTTPURLResponse)

    private let lock = NSLock()
    private var handlers: [Handler] = []
    private var fallbackHandler: Handler?
    private(set) var recordedRequests: [URLRequest] = []

    init(fallback: Handler? = nil) {
        self.fallbackHandler = fallback
    }

    func enqueue(statusCode: Int = 200, json: String, headers: [String: String] = ["Content-Type": "application/json"]) {
        enqueue { req in
            let resp = HTTPURLResponse(
                url: req.url ?? URL(string: "https://xboxlive.com")!,
                statusCode: statusCode,
                httpVersion: "HTTP/1.1",
                headerFields: headers
            )!
            return (Data(json.utf8), resp)
        }
    }

    func enqueue(_ handler: @escaping Handler) {
        lock.lock()
        defer { lock.unlock() }
        handlers.append(handler)
    }

    func setFallback(_ handler: @escaping Handler) {
        lock.lock()
        defer { lock.unlock() }
        fallbackHandler = handler
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let handler: Handler? = lock.withLock {
            recordedRequests.append(request)
            if !handlers.isEmpty {
                return handlers.removeFirst()
            }
            return fallbackHandler
        }

        guard let handler else {
            XCTFail("Unexpected HTTP request with no queued handler: \(request.httpMethod ?? "GET") \(request.url?.absoluteString ?? "")")
            throw XboxNetworkError.invalidResponse
        }
        return try handler(request)
    }
}

private extension NSLock {
    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock()
        defer { unlock() }
        return try body()
    }
}
