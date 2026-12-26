import DividendCore
import Foundation
import Testing
@testable import DividendStore

@MainActor @Suite struct RecommendModelTests {
    let stocks = [listing("000010", price: 10_000, roe: 5, cap: 300), listing("000020", price: 5_000, roe: 15, cap: 100),
                  listing("000030", price: 20_000, roe: nil, cap: 200)]
    func make(synced: Bool = true, later: TimeInterval = 60) async throws -> (RecommendModel, MarketStore, FakeProvider) {
        let store = try makeStore(), f = FakeProvider(stocks: stocks, payers: Set(stocks.map(\.code)))
        let sync = ScreenerSync(store: store, directory: f, quotes: f, dividends: f, now: { now })
        if synced { try await sync.run(force: false) { _ in }; await f.resetCalls() }
        let laterSync = ScreenerSync(store: store, directory: f, quotes: f, dividends: f, now: { now + later })
        return (RecommendModel(store: store, sync: laterSync, now: { now + later }), store, f)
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
    @Test func typedConditionsSurviveTabChanges() async throws {
        let (m, store, _) = try await make()
        await m.load()
        m.texts[.roe] = "12"
        await m.load()
        #expect(m.texts[.roe] == "12")
        // 백업을 가져온 뒤에는 저장된 조건으로 바뀌어야 한다.
        await m.search()
        try await store.saveCriteria(ScreenCriteria(limits: [.per: 20]))
        await m.criteriaReplaced()
        #expect(m.texts == [.per: "20"] && m.output == nil)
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
        #expect(m.outdatedCount == 0)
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
    @Test func newListingDoesNotBlockSearch() async throws {
        let (m, _, f) = try await make(later: 2 * 86_400)
        await f.set(stocks: stocks + [listing("000099")])
        await m.search()
        #expect(!m.needsDownloadConsent && m.output?.matches.count == 3 && m.outdatedCount == 1)
        #expect(await f.dividendCalls.isEmpty)
        await m.search(allowsDownload: true)
        #expect(await f.dividendCalls == ["000099"])
        #expect(m.outdatedCount == 0)
    }
    @Test func offlineWithOldDataStillSearches() async throws {
        let (m, _, f) = try await make(later: 8 * 86_400)
        await f.set(listingError: URLError(.notConnectedToInternet))
        await m.search()
        #expect(m.output?.matches.count == 3 && m.outdatedCount == 3)
        #expect(m.message == ErrorText.describe(URLError(.notConnectedToInternet)))
    }
    @Test func searchRefreshesOldPrices() async throws {
        let (m, _, f) = try await make(later: 2 * 86_400)
        await f.set(stocks: [listing("000010", price: 5_000, roe: 5)])
        await m.search()
        #expect(m.output?.matches.map(\.price) == [5_000])
        #expect(m.listingsAt == now + 2 * 86_400)
    }
    @Test func changedMasterFormatIsReported() async throws {
        let (m, _, f) = try await make()
        await f.set(listingError: MasterFileError.unexpectedFormat)
        await m.search(allowsDownload: true, force: true)
        #expect(m.message == ErrorText.describe(MasterFileError.unexpectedFormat))
        #expect(m.output?.matches.count == 3)
    }
    @Test func screeningDoesNotFreezeTheMainThread() async throws {
        let (m, store, _) = try await make()
        let many = (100_000..<100_400).map { listing("\($0)") }
        try await store.apply(listings: stocks + many, at: now)
        for start in stride(from: 0, to: many.count, by: 50) {
            let batch = many[start..<start + 50].map { stock in
                (stock.code, ["20260315", "20260415", "20260515", "20260615"].map { dividend(stock.code, $0, .interim, 100, "20260828") })
            }
            try await store.apply(dividendBatch: Dictionary(uniqueKeysWithValues: batch), fetchedAt: now)
        }
        let clock = ContinuousClock()
        let screening = try await Task.detached { try await clock.measure { _ = try await store.screen(ScreenCriteria(), asOf: today) } }.value
        var last = clock.now, longest = Duration.zero
        let search = Task { await m.search() }
        while m.output == nil {
            try await Task.sleep(for: .milliseconds(2))
            longest = max(longest, last.duration(to: clock.now))
            last = clock.now
        }
        await search.value
        #expect(longest < screening / 2, "가장 긴 멈춤 \(longest), 조회 \(screening)")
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
