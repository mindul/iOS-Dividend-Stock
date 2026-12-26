import Foundation

public enum KISError: Error, Equatable {
    case missingCredentials, invalidCredentials, rateLimited, api(code: String, message: String), malformedResponse
}

enum KISEndpoint {
    static let base = URL(string: "https://openapi.koreainvestment.com:9443")!
}

/// 접속 토큰을 Keychain에 두고 다시 쓴다. 발급은 1분에 한 번만 되므로 동시에 요청해도 한 번만 발급한다.
public actor KISTokenProvider {
    private struct StoredToken: Codable {
        let value: String
        let expiresAt: Date
        /// 키를 바꾼 뒤 예전 키의 토큰을 쓰지 않도록 함께 저장한다.
        let appKey: String
    }

    private let vault: CredentialVault
    private let store: any SecretStore
    private let transport: any HTTPTransport
    private let sleeper: any Sleeper
    private let now: @Sendable () -> Date
    private var pending: (id: UUID, appKey: String, task: Task<String, any Error>)?

    public init(
        vault: CredentialVault, store: any SecretStore, transport: any HTTPTransport,
        sleeper: any Sleeper = TaskSleeper(), now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.vault = vault
        self.store = store
        self.transport = transport
        self.sleeper = sleeper
        self.now = now
    }

    public func token() async throws -> String {
        guard let credentials = try vault.load() else { throw KISError.missingCredentials }
        if let stored = try storedToken(), stored.appKey == credentials.appKey,
           stored.expiresAt.timeIntervalSince(now()) > 600 {
            return stored.value
        }
        if let pending, pending.appKey == credentials.appKey { return try await Self.value(of: pending.task) }
        let id = UUID()
        let task = Task {
            defer { if pending?.id == id { pending = nil } }
            return try await issue(credentials)
        }
        pending = (id, credentials.appKey, task)
        return try await Self.value(of: task)
    }

    /// 기다리는 쪽이 취소되면 바로 돌아온다. 발급은 다른 요청을 위해 계속한다.
    private static func value(of task: Task<String, any Error>) async throws -> String {
        let (stream, continuation) = AsyncThrowingStream<String, any Error>.makeStream()
        Task {
            do {
                continuation.yield(try await task.value)
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        for try await value in stream { return value }
        throw CancellationError()
    }

    /// 서버가 거부한 토큰만 버린다. 다른 요청이 이미 새로 발급했다면 그대로 둔다.
    public func invalidate(_ token: String) {
        if let stored = try? storedToken(), stored.value == token { try? store.delete(CredentialVault.tokenKey) }
    }

    private func storedToken() throws -> StoredToken? {
        guard let text = try store.read(CredentialVault.tokenKey) else { return nil }
        return try? JSONDecoder().decode(StoredToken.self, from: Data(text.utf8))
    }

    private func issue(_ credentials: KISCredentials) async throws -> String {
        struct Reply: Decodable {
            let access_token, access_token_token_expired, error_code, error_description: String?
        }
        var request = URLRequest(url: KISEndpoint.base.appending(path: "oauth2/tokenP"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONEncoder().encode([
            "grant_type": "client_credentials", "appkey": credentials.appKey, "appsecret": credentials.appSecret,
        ])
        for attempt in 0...1 {
            let (data, _) = try await transport.send(request)
            guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw KISError.malformedResponse }
            if let value = reply.access_token {
                guard let expiresAt = reply.access_token_token_expired.flatMap(Self.parseExpiry) else { throw KISError.malformedResponse }
                let stored = StoredToken(value: value, expiresAt: expiresAt, appKey: credentials.appKey)
                try store.write(String(decoding: JSONEncoder().encode(stored), as: UTF8.self), for: CredentialVault.tokenKey)
                return value
            }
            switch reply.error_code {
            case "EGW00133" where attempt == 0: try await sleeper.sleep(seconds: 60)
            case "EGW00133": throw KISError.rateLimited
            case "EGW00103", "EGW00105": throw KISError.invalidCredentials
            default:
                throw KISError.api(
                    code: reply.error_code ?? "", message: redact(reply.error_description ?? "", credentials: credentials, token: nil))
            }
        }
        throw KISError.rateLimited
    }

    private static func parseExpiry(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Seoul")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: text)
    }
}

func redact(_ text: String, credentials: KISCredentials, token: String?) -> String {
    [credentials.appKey, credentials.appSecret, token].compactMap { $0 }.reduce(text) { $0.replacingOccurrences(of: $1, with: "***") }
}
