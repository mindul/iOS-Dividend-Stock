import DividendCore
import Foundation
import Testing
@testable import DividendStore

@MainActor @Suite struct RecommendModelTests {
    let stocks = [listing("000010", price: 10_000, roe: 5, cap: 300), listing("000020", price: 5_000, roe: 15, cap: 100),
                  listing("000030", price: 20_000, roe: nil, cap: 200)]
    func make(synced: Bool = true) async throws -> (RecommendModel, MarketStore, FakeProvider) {
        let store = try makeStore(), f = FakeProvider(stocks: stocks, payers: Set(stocks.map(\.code)))
        let sync = ScreenerSync(store: store, directory: f, quotes: f, dividends: f, now: { now })
        if synced { try await sync.run(force: false) { _ in }; await f.resetCalls() }
        return (RecommendModel(store: store, sync: sync, now: { now }), store, f)
    }
    @Test func startsWithAnything() async throws {
        let (m, _, _) = try await make()
        await m.load()
        #expect(CriterionKind.allCases.allSatisfy { m.texts[$0, default: ""].isEmpty })
        await m.search()
        #expect(m.output?.matches.count == 3)
    }
    @Test func decimalROEIsRejected() async throws {
        let (m, store, _) = try await make()
        m.texts[.roe] = "10.5"
        await m.search()
        #expect(m.errors[.roe] == "정수로 입력하세요" && m.output == nil)
        #expect(try await store.criteria() == ScreenCriteria())
        m.texts[.roe] = "10"
        await m.search()
        #expect(m.errors.isEmpty && m.output?.matches.map(\.id) == ["000020"])
        #expect(m.output?.unavailable.map(\.id) == ["000030"])
    }
    @Test func pbrDecimalIsRemembered() async throws {
        let (m, store, f) = try await make()
        m.texts[.pbr] = "0.85"
        m.texts[.roe] = "10"
        await m.search()
        #expect(try await store.criteria().limits == [.pbr: Decimal(string: "0.85")!, .roe: 10])
        let again = RecommendModel(store: store, sync: ScreenerSync(store: store, directory: f, quotes: f, dividends: f, now: { now }), now: { now })
        await again.load()
        #expect(again.texts[.pbr] == "0.85" && again.texts[.roe] == "10")
    }
    @Test func resetClearsEverything() async throws {
        let (m, store, _) = try await make()
        m.texts[.per] = "20"
        await m.search()
        await m.reset()
        #expect(m.texts.values.allSatisfy(\.isEmpty) && m.output == nil)
        #expect(try await store.criteria() == ScreenCriteria())
    }
    @Test func sorting() async throws {
        let (m, _, _) = try await make()
        await m.search()
        #expect(m.rows.map(\.id) == ["000020", "000010", "000030"]) // 수익률 10%, 5%, 2.5%
        m.sort = .per
        #expect(m.rows.map(\.id) == ["000020", "000010", "000030"])
        m.sort = .roe
        #expect(m.rows.map(\.id) == ["000020", "000010", "000030"]) // 값이 없으면 뒤로
        m.sort = .marketCap
        #expect(m.rows.map(\.id) == ["000010", "000030", "000020"])
    }
    @Test func firstDownloadAsksBeforeStarting() async throws {
        let (m, _, f) = try await make(synced: false)
        await m.search()
        #expect(m.needsDownloadConsent && m.output == nil)
        #expect(await f.dividendCalls.isEmpty)
        await m.search(allowsDownload: true)
        #expect(!m.needsDownloadConsent && m.output?.matches.count == 3 && m.progress == nil)
    }
    @Test func searchingIsVisibleWhileRunning() async throws {
        let (m, _, _) = try await make()
        let search = Task { await m.search() }
        while m.output == nil, !m.isSearching { await Task.yield() }
        #expect(m.isSearching && m.output == nil)
        await search.value
        #expect(!m.isSearching && m.output != nil)
    }
    @Test func failedDownloadExplainsAndKeepsOldResults() async throws {
        let (m, store, f) = try await make()
        await f.set(failures: Dictionary(uniqueKeysWithValues: stocks.map { ($0.code, KISError.missingCredentials) }))
        await m.search(allowsDownload: true, force: true)
        #expect(m.message == ErrorText.describe(KISError.missingCredentials))
        #expect(m.output?.matches.count == 3)
        _ = store
    }
}
