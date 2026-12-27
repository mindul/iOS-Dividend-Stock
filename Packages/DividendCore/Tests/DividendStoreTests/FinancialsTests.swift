import DividendCore
import Foundation
import Testing
@testable import DividendStore

private actor FakeFinancials: FinancialsProvider {
    nonisolated let isReady = true
    private(set) var calls: [String] = []
    private let values: [String: Financials]
    private var error: (any Error)?

    init(_ values: [String: Financials]) { self.values = values }
    func set(error: (any Error)?) { self.error = error }
    func reset() { calls = [] }
    func financials(code: String, asOf: DayDate) async throws -> Financials? {
        calls.append(code)
        if let error { throw error }
        return values[code]
    }
}

@Suite struct FinancialsTests {
    /// 보통주 시가총액 100억과 우선주 100억.
    let stocks = [
        listing("000010", price: 10_000, roe: nil, cap: 100),
        listing("000015", preferredOf: "000010", price: 5_000, cap: 100),
        listing("000020"),
    ]
    private let source = FakeFinancials([
        "000010": Financials(netIncome: 2_000_000_000, equity: 40_000_000_000, previousEquity: 40_000_000_000, month: "202609"),
    ])

    private func sync(_ store: MarketStore, _ provider: FakeProvider, at date: Date = now) -> ScreenerSync {
        ScreenerSync(store: store, directory: provider, quotes: provider, dividends: provider, financials: source, now: { date })
    }

    @Test func dartReplacesBrokerValuesForBothShareClasses() async throws {
        let s = try makeStore(), f = FakeProvider(stocks: stocks, payers: ["000010", "000015", "000020"])
        try await sync(s, f).run(force: false) { _ in }
        #expect(await Set(source.calls) == ["000010", "000020"])
        let output = try await s.screen(ScreenCriteria(), asOf: today)
        let rows = Dictionary(uniqueKeysWithValues: output.matches.map { ($0.id, $0) })
        // 시가총액 200억 ÷ 순이익 20억 = 10, 200억 ÷ 자본 400억 = 0.5
        let common = try #require(rows["000010"])
        #expect(common.metrics.values[.per] == .value(10))
        #expect(common.metrics.values[.pbr] == .value(Decimal(string: "0.5")!))
        #expect(common.metrics.values[.roe] == .value(5))
        #expect(common.dartMonth == "202609")
        // 가격이 보통주의 절반인 우선주는 PER도 절반이다.
        let preferred = try #require(rows["000015"])
        #expect(preferred.metrics.values[.per] == .value(5))
        #expect(preferred.metrics.values[.roe] == .value(5))
        // DART에 없으면 증권사 값을 쓴다.
        let other = try #require(rows["000020"])
        #expect(other.dartMonth == nil)
        #expect(other.metrics.values[.roe] == .value(12))
        let detail = try #require(try await s.stockDetail(code: "000010", asOf: today))
        #expect(detail.row.metrics.values[.per] == .value(10))
        #expect(detail.row.dartMonth == "202609")
    }

    @Test func reportsAreKeptUntilTheNextOne() async throws {
        let s = try makeStore(), f = FakeProvider(stocks: stocks, payers: ["000010", "000020"])
        try await sync(s, f).run(force: false) { _ in }
        #expect(try await sync(s, f).status() == .current)
        await source.reset()
        try await sync(s, f, at: now + 60).run(force: true) { _ in }
        #expect(await source.calls.isEmpty)
        // 자료가 없던 회사만 일주일 뒤 다시 묻는다.
        try await sync(s, f, at: now + 8 * 86_400).run(force: false) { _ in }
        #expect(await source.calls == ["000020"])
    }

    @Test func keyErrorKeepsBrokerValues() async throws {
        let s = try makeStore(), f = FakeProvider(stocks: stocks, payers: ["000010", "000020"])
        await source.set(error: DARTError.invalidKey)
        let report = try await sync(s, f).run(force: false) { _ in }
        #expect(report.financialsError as? DARTError == .invalidKey)
        #expect(try await sync(s, f).status() == .outdated(2))
        #expect(try await s.screen(ScreenCriteria(), asOf: today).matches.count == 2)
        await source.set(error: nil)
        try await sync(s, f).run(force: false) { _ in }
        #expect(try await sync(s, f).status() == .current)
    }

    @Test func otherFiscalYearsUseBrokerValues() async throws {
        let march = StockListing(
            code: "000010", name: "삼월", market: .kospi, group: "ST", isPreferred: false, isSuspended: false, commonCode: nil,
            basePrice: 1000, roe: 3, fiscalMonth: "202609", settlementMonth: 3, marketCap: 10)
        let s = try makeStore(), f = FakeProvider(stocks: [march], payers: ["000010"])
        try await sync(s, f).run(force: false) { _ in }
        #expect(await source.calls.isEmpty)
        #expect(try await sync(s, f).status() == .current)
    }
}
