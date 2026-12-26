import Foundation
import Testing
@testable import DividendCore

@Suite struct KISTokenProviderTests {
    @Test func concurrentCallersShareOneToken() async throws {
        let h = try KISHarness { _, _ in KISHarness.token() }
        let values = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<10 { group.addTask { try await h.tokens.token() } }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        #expect(values == Array(repeating: "TOKEN", count: 10))
        #expect(h.transport.requests.count == 1)
    }
    @Test func storedTokenIsReusedByNewProvider() async throws {
        let h = try KISHarness { _, _ in KISHarness.token(expires: "2026-12-26 10:00:00") }
        _ = try await h.tokens.token()
        let second = KISTokenProvider(vault: h.vault, store: h.store, transport: h.transport, sleeper: h.sleeper, now: { KISHarness.now })
        #expect(try await second.token() == "TOKEN")
        #expect(h.transport.requests.count == 1)
    }
    @Test func tokenRefreshesNearExpiry() async throws {
        let h = try KISHarness { _, i in KISHarness.token("T\(i)", expires: i == 0 ? "2026-12-26 09:05:00" : "2026-12-27 09:00:00") }
        #expect(try await h.tokens.token() == "T0")
        #expect(try await h.tokens.token() == "T1")
    }
    @Test func tokenRateLimitRetriesOnce() async throws {
        let h = try KISHarness { _, i in i == 0 ? KISHarness.tokenFailure("EGW00133") : KISHarness.token() }
        #expect(try await h.tokens.token() == "TOKEN")
        #expect(h.sleeper.sleeps == [60])
    }
    @Test func tokenRateLimitTwiceFails() async throws {
        let h = try KISHarness { _, _ in KISHarness.tokenFailure("EGW00133") }
        await #expect(throws: KISError.rateLimited) { try await h.tokens.token() }
        #expect(h.transport.requests.count == 2)
    }
    @Test func wrongKeyIsReportedAsInvalid() async throws {
        let h = try KISHarness { _, _ in KISHarness.tokenFailure("EGW00103", "유효하지 않은 AppKey입니다.") }
        await #expect(throws: KISError.invalidCredentials) { try await h.tokens.token() }
    }
    @Test func pastedKeyIsTrimmed() {
        #expect(KISCredentials(appKey: " abc\n", appSecret: "\td ")?.appKey == "abc")
        #expect(KISCredentials(appKey: " abc\n", appSecret: "\td ")?.appSecret == "d")
        #expect(KISCredentials(appKey: " ", appSecret: "x") == nil)
    }
    @Test func changingKeyDropsToken() async throws {
        let h = try KISHarness { _, i in KISHarness.token("T\(i)") }
        #expect(try await h.tokens.token() == "T0")
        try h.vault.save(#require(KISCredentials(appKey: "NEW", appSecret: "NEW")))
        #expect(try await h.tokens.token() == "T1")
    }
    @Test func missingCredentials() async throws {
        let h = try KISHarness { _, _ in KISHarness.token() }
        try h.vault.clear()
        await #expect(throws: KISError.missingCredentials) { try await h.tokens.token() }
        #expect(h.transport.requests.isEmpty)
    }
    @Test func invalidatingAnOldTokenKeepsTheNewOne() async throws {
        let h = try KISHarness { _, i in KISHarness.token("T\(i)") }
        _ = try await h.tokens.token()
        await h.tokens.invalidate("OLD")
        #expect(try await h.tokens.token() == "T0")
    }
}
