import Foundation
import Testing
@testable import DividendCore

func fixture(_ name: String) throws -> Data {
    try Data(contentsOf: #require(Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: nil)))
}

/// 요청을 기록하고 준비된 응답을 돌려준다.
final class StubTransport: HTTPTransport, @unchecked Sendable {
    typealias Reply = (status: Int, body: Data)
    private let lock = NSLock()
    private var recorded: [URLRequest] = []
    private let handler: @Sendable (URLRequest, Int) throws -> Reply

    /// `handler`의 두 번째 값은 지금까지 받은 요청 수(0부터)다.
    init(_ handler: @escaping @Sendable (URLRequest, Int) throws -> Reply) { self.handler = handler }

    var requests: [URLRequest] { lock.withLock { recorded } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let index = lock.withLock { recorded.append(request); return recorded.count - 1 }
        await Task.yield()
        let reply = try handler(request, index)
        return (reply.body, HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: nil, headerFields: nil)!)
    }
}
