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

final class InMemorySecretStore: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]
    func read(_ key: String) throws -> String? { lock.withLock { values[key] } }
    func write(_ value: String, for key: String) throws { lock.withLock { values[key] = value } }
    func delete(_ key: String) throws { lock.withLock { values[key] = nil } }
}

final class RecordingSleeper: Sleeper, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [Double] = []
    var sleeps: [Double] { lock.withLock { recorded } }
    func sleep(seconds: Double) async throws { lock.withLock { recorded.append(seconds) } }
}

/// 60초 대기를 1초로 줄인 것.
struct SlowSleeper: Sleeper {
    func sleep(seconds: Double) async throws { try await Task.sleep(for: .seconds(1)) }
}

/// 가짜 서버에 연결된 API 클라이언트 묶음.
struct KISHarness {
    let store = InMemorySecretStore(), sleeper = RecordingSleeper()
    let vault: CredentialVault, tokens: KISTokenProvider, client: KISClient, transport: StubTransport
    static let now = Date(timeIntervalSince1970: 1_798_243_200) // 2026-12-26 09:00 KST

    init(_ handler: @escaping @Sendable (URLRequest, Int) throws -> StubTransport.Reply) throws {
        transport = StubTransport(handler)
        vault = CredentialVault(store: store)
        try vault.save(#require(KISCredentials(appKey: "KEY123", appSecret: "SECRET456")))
        tokens = KISTokenProvider(vault: vault, store: store, transport: transport, sleeper: sleeper, now: { Self.now })
        client = KISClient(vault: vault, tokens: tokens, transport: transport,
                           limiter: RateLimiter(perSecond: 1000, maxConcurrent: 4, sleeper: sleeper), sleeper: sleeper, now: { Self.now })
    }
    static func token(_ value: String = "TOKEN", expires: String = "2026-12-27 09:00:00") -> StubTransport.Reply {
        (200, Data(#"{"access_token":"\#(value)","access_token_token_expired":"\#(expires)","expires_in":86400}"#.utf8))
    }
    static func failure(_ code: String, _ message: String = "오류", status: Int = 500) -> StubTransport.Reply {
        (status, Data(#"{"rt_cd":"1","msg_cd":"\#(code)","msg1":"\#(message)"}"#.utf8))
    }
    static func tokenFailure(_ code: String, _ message: String = "오류") -> StubTransport.Reply {
        (403, Data(#"{"error_code":"\#(code)","error_description":"\#(message)"}"#.utf8))
    }
    static let quote: StubTransport.Reply = (200, Data(#"{"rt_cd":"0","output":{"stck_prpr":"159500","eps":"8973.00","bps":"89409.00"}}"#.utf8))
}

extension URLRequest { var isTokenRequest: Bool { url!.path == "/oauth2/tokenP" } }
