import DividendCore
import Foundation
import Testing
@testable import DividendStore

@MainActor @Suite struct AppModelTests {
    func model(_ provider: FakeProvider = FakeProvider(stocks: [ktng], payers: []), expiry: InstallExpiry? = nil) async throws -> AppModel {
        let store = try makeStore()
        try await store.apply(listings: [ktng, listing("000001", price: 5000)], at: now)
        try await store.apply(dividends: ktngDividends, for: "033780", fetchedAt: now)
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let secrets = MemorySecrets(), vault = CredentialVault(store: secrets), transport = ReplyTransport()
        return AppModel(
            store: store, refresher: RefreshService(store: store, directory: provider, quotes: provider, dividends: provider, now: { now }),
            sync: ScreenerSync(store: store, directory: provider, quotes: provider, dividends: provider, now: { now }),
            vault: vault, tokens: KISTokenProvider(vault: vault, store: secrets, transport: transport, now: { now }),
            calendar: try .bundled(), expiry: expiry, defaults: defaults, now: { now })
    }
    @Test func storeWorkLeavesTheMainThread() async throws {
        let m = try await model()
        #expect(try await m.store.inBackground { _ in pthread_main_np() == 0 })
        #expect(try await m.search("KT").map(\.code) == ["033780"])
    }
    /// 저장된 일정을 읽기 전에 재설치 알림만 예약하면 이미 예약된 배당 알림이 지워진다.
    @Test func reinstallReminderWaitsForTheDashboard() async throws {
        let m = try await model(expiry: InstallExpiry(date: now + 6 * 86_400))
        m.notificationsEnabled = true
        #expect(m.plannedNotifications.isEmpty)
        await m.reload()
        #expect(m.plannedNotifications.map(\.id) == ["reinstall"])
        m.notificationsEnabled = false
        #expect(m.plannedNotifications.isEmpty)
    }
    /// 분할 전에 10주를 산 사람이 거래를 50주로 고쳤을 때 받은 배당도 맞아야 한다.
    @Test func splitAdjustsYieldForecastAndReceived() async throws {
        let m = try await model()
        try await m.store.apply(listings: [listing("033780", price: 20_000, face: 1000), listing("000001", price: 5000)], at: now)
        let old = ktngDividends.map { DividendRecord(code: $0.code, recordDate: $0.recordDate, kind: $0.kind, amount: $0.amount, payDate: $0.payDate, faceValue: 5000) }
        try await m.store.apply(dividends: old, for: "033780", fetchedAt: now)
        try await m.saveTrade(trade(.buy, "20260105", 50, 20_000))
        #expect(m.holdings.first?.yieldOnCost == Decimal(string: "6.6"))
        #expect(m.dashboard?.received.payments.map(\.gross) == [46_000, 20_000])
        #expect(m.dashboard?.summary.payments.map(\.gross) == [46_000, 20_000])
        #expect(try await m.store.screen(ScreenCriteria(), asOf: today).matches.first?.metrics.values[.dividendYield] == .value(Decimal(string: "6.6")!))
        // 이력에는 발표된 금액이 그대로 남는다.
        #expect(try await m.store.dividendRecords(code: "033780").map(\.amount) == [0, 2000, 4600])
        // 직접 고친 금액도 발표된 금액으로 보고 똑같이 맞춘다.
        try await m.setOverride(old[1], amount: 3000, payDate: old[1].payDate)
        #expect(m.dashboard?.received.payments.map(\.gross) == [46_000, 30_000])
    }
    // 보유
    @Test func yieldOnCostAndMissingPrice() async throws {
        let m = try await model()
        try await m.saveTrade(trade(.buy, "20260105", 10))
        let row = try #require(m.holdings.first)
        #expect(row.yieldOnCost == Decimal(string: "6.6"))
        #expect(row.price == nil && row.profit == nil)
        try await m.store.apply(quote: Quote(code: "033780", price: 159_500, perShare: PerShare(eps: 1, bps: 1), fetchedAt: now))
        await m.reload()
        #expect(m.holdings.first?.profit == 595_000)
    }
    @Test func fullySoldStockLeavesTheList() async throws {
        let m = try await model()
        try await m.saveTrade(trade(.buy, "20260105", 10))
        try await m.saveTrade(trade(.sell, "20260301", 10))
        #expect(m.holdings.isEmpty)
        #expect(m.soldOut.map(\.code) == ["033780"])
    }
    // 배당
    @Test func dashboardMonthsAndSchedule() async throws {
        let m = try await model()
        try await m.saveTrade(trade(.buy, "20260105", 10))
        let d = try #require(m.dashboard)
        #expect(d.months.count == 13)
        #expect(d.months.first.map { [$0.year, $0.month] } == [2026, 12])
        #expect(d.months.last.map { [$0.year, $0.month] } == [2027, 12])
        #expect(d.months.filter { $0.confirmed + $0.estimated > 0 }.map(\.month) == [4, 9])
        let first = try #require(d.schedule.first)
        #expect(first.kind == .lastBuy && first.date == day("20261228") && !first.isAmountKnown)
        #expect(d.schedule.map(\.date) == d.schedule.map(\.date).sorted())
        #expect(!d.schedule.contains { $0.date < today })
    }
    @Test func receivedUsesTheQuantityHeldAtEachRecordDate() async throws {
        let m = try await model()
        // 2월 결산배당은 10주, 8월 중간배당은 4주로 받았다.
        try await m.saveTrade(trade(.buy, "20260105", 10))
        try await m.saveTrade(trade(.sell, "20260601", 6))
        #expect(m.dashboard?.received.payments.map(\.quantity) == [10, 4])
        #expect(m.dashboard?.received.confirmedNet == Decimal(38_916 + 6_768))
        // 모두 팔아도 받은 배당은 남는다.
        try await m.saveTrade(trade(.sell, "20261001", 4))
        #expect(m.dashboard?.received.confirmedNet == 45_684)
        #expect(m.dashboard?.summary.payments.isEmpty == true)
    }
    @Test func receivedCountsOnlyDividendsPaidInTheLastYear() async throws {
        let m = try await model()
        let records = [
            dividend("000001", "20251130", .interim, 100, "20251225"), // 1년보다 전
            dividend("000001", "20251201", .settlement, 200, "20251226"), // 정확히 1년 전
            dividend("000001", "20260930", .interim, 300, "20261225"), // 어제 지급
            dividend("000001", "20261130", .settlement, 400, "20261226"), // 오늘 지급: 예상에 들어간다
            dividend("000001", "20261215", .interim, 500, ""), // 지급일 미정
        ]
        try await m.store.apply(dividends: records, for: "000001", fetchedAt: now)
        try await m.saveTrade(trade(.buy, "20250105", 1, code: "000001"))
        #expect(m.dashboard?.received.payments.map(\.perShare) == [200, 300])
    }
    @Test func watchedStockShowsLastBuyOnly() async throws {
        let m = try await model()
        try await m.toggleWatch(code: "033780")
        #expect(m.dashboard?.schedule.map(\.kind) == [.lastBuy])
        #expect(m.dashboard?.summary.payments.isEmpty == true)
    }
    @Test func taxRateChangesForecast() async throws {
        let m = try await model()
        try await m.saveTrade(trade(.buy, "20260105", 10))
        #expect(m.dashboard?.summary.estimatedNet == 55836)
        m.taxPercent = 0
        await m.reload()
        #expect(m.dashboard?.summary.estimatedNet == 66000)
    }
    @Test func adjustedEstimateIsMarkedInSchedule() async throws {
        let m = try await model()
        let rows = [("20250930", 370, "20251119"), ("20251231", 567, "20260417"), ("20260331", 372, "20260529"),
                    ("20260630", 374, "20260828"), ("20260930", 4601, "20261127")]
        let records = rows.map { dividend("000001", $0.0, $0.0.hasSuffix("1231") ? .settlement : .interim, Decimal($0.1), $0.2) }
        try await m.store.apply(dividends: records, for: "000001", fetchedAt: now)
        try await m.saveTrade(trade(.buy, "20250105", 10, code: "000001"))
        let adjusted = try #require(m.dashboard).schedule.filter(\.isOutlierAdjusted)
        #expect(adjusted.map(\.date) == [day("20271127")])
        #expect(adjusted.allSatisfy { ($0.net ?? 0) < 10_000 })
    }
    // 관심
    @Test func watchOrderFollowsCriteria() async throws {
        let m = try await model()
        try await m.toggleWatch(code: "000001")
        try await m.toggleWatch(code: "033780")
        #expect(m.watch.map(\.id) == ["000001", "033780"])
        try await m.store.saveCriteria(ScreenCriteria(limits: [.dividendYield: 4, .marketCap: 1000]))
        try await m.store.apply(quote: Quote(code: "033780", price: 159_500, perShare: PerShare(eps: 1, bps: 1), fetchedAt: now))
        await m.reload()
        #expect(m.watch.map(\.id) == ["033780", "000001"])
        #expect(m.watch.first?.result.passCount == 2)
    }
    @Test func togglingTwiceRemovesWithoutDuplicates() async throws {
        let m = try await model()
        try await m.toggleWatch(code: "033780")
        #expect(m.watchCodes == ["033780"])
        try await m.toggleWatch(code: "033780")
        #expect(m.watch.isEmpty)
    }
    @Test func targetPriceReached() async throws {
        let m = try await model()
        try await m.saveWatch(WatchEntry(code: "033780", memo: "", targetPrice: 160_000, createdAt: now))
        #expect(m.watch.first?.reachedTarget == false) // 현재가를 아직 모름
        try await m.store.apply(quote: Quote(code: "033780", price: 159_500, perShare: PerShare(eps: 1, bps: 1), fetchedAt: now))
        await m.reload()
        #expect(m.watch.first?.reachedTarget == true)
    }
    @Test func refreshRequestedWhileRunningIsNotLost() async throws {
        let provider = FakeProvider(stocks: [ktng, listing("000001", price: 5000)])
        await provider.set(quoteDelay: .milliseconds(200))
        let m = try await model(provider)
        try await m.toggleWatch(code: "033780")
        let first = Task { await m.refresh(force: false) }
        while await provider.quoteCalls.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        try await m.toggleWatch(code: "000001")
        await m.refresh(force: false)
        await first.value
        #expect(m.watch.allSatisfy(\.hasQuote) && m.watch.count == 2)
        #expect(await provider.quoteCalls.sorted() == ["000001", "033780"])
    }
    @Test func failedQuoteKeepsItsOldTime() async throws {
        let provider = FakeProvider(stocks: [ktng])
        await provider.set(failures: ["033780": KISError.malformedResponse])
        let m = try await model(provider)
        let old = now - 3 * 86_400
        try await m.store.apply(quote: Quote(code: "033780", price: 159_500, perShare: PerShare(eps: 1, bps: 1), fetchedAt: old))
        try await m.toggleWatch(code: "033780")
        await m.refresh(force: false)
        #expect(m.watch.first?.quoteDate == old && m.failedCodes == ["033780"])
    }
    @Test func queuedForcedRefreshStaysForced() async throws {
        let provider = FakeProvider(stocks: [ktng])
        await provider.set(quoteDelay: .milliseconds(200))
        let m = try await model(provider)
        try await m.toggleWatch(code: "033780")
        let first = Task { await m.refresh(force: false) }
        while await provider.quoteCalls.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        await m.refresh(force: true)
        await first.value
        #expect(await provider.quoteCalls.count == 2)
    }
    @Test func twoPaymentsOnOneDayAreBothShownAndNotified() async throws {
        let m = try await model()
        let pair = [dividend("000001", "20261130", .settlement, 100, "20270115"), dividend("000001", "20261130", .interim, 100, "20270115")]
        try await m.store.apply(dividends: pair, for: "000001", fetchedAt: now)
        try await m.saveTrade(trade(.buy, "20260105", 10, code: "000001"))
        m.notificationsEnabled = true
        let payments = try #require(m.dashboard).schedule.filter { $0.kind == .payment && $0.date == day("20270115") }
        #expect(payments.count == 2 && Set(payments.map(\.id)).count == 2)
        #expect(Set(m.plannedNotifications.map(\.id)).count == 2)
    }
    @Test func sameLastBuyDayIsOneRow() async throws {
        let m = try await model()
        let pair = [dividend("000001", "20270226", .settlement, 100, "20270415"), dividend("000001", "20270226", .interim, 0, "")]
        try await m.store.apply(dividends: pair, for: "000001", fetchedAt: now)
        try await m.toggleWatch(code: "000001")
        let rows = try #require(m.dashboard).schedule.filter { $0.kind == .lastBuy }
        #expect(rows.count == 1 && rows.first?.isAmountKnown == true)
    }
    // 관심종목 편집
    @Test func deletingSelectedWatchesKeepsTheRest() async throws {
        let m = try await model()
        try await m.toggleWatch(code: "033780")
        try await m.toggleWatch(code: "000001")
        try await m.saveTrade(trade(.buy, "20260105", 10))
        try await m.deleteWatch(codes: ["033780", "없는종목"])
        #expect(m.watch.map(\.id) == ["000001"])
        #expect(m.holdings.count == 1)
        try await m.deleteWatch(codes: ["000001"])
        #expect(m.watch.isEmpty)
    }
    @Test func deletingHoldingsRemovesAllTheirTrades() async throws {
        let m = try await model()
        try await m.saveTrade(trade(.buy, "20260105", 10))
        try await m.saveTrade(trade(.sell, "20260301", 4))
        try await m.saveTrade(trade(.buy, "20260105", 3, code: "000001"))
        try await m.saveTrade(trade(.sell, "20260301", 3, code: "000001"))
        try await m.toggleWatch(code: "033780")
        try await m.deleteHoldings(codes: ["033780"])
        #expect(m.holdings.isEmpty && m.soldOut.map(\.code) == ["000001"])
        #expect(m.dashboard?.summary.payments.isEmpty == true)
        #expect(m.watch.count == 1)
        try await m.deleteHoldings(codes: ["000001"])
        #expect(try await m.store.trades(code: nil).isEmpty)
    }
    // 종목 상세
    @Test func detailUsesCurrentPriceForUnwatchedStock() async throws {
        let provider = FakeProvider(stocks: [ktng]), m = try await model(provider)
        let before = try #require(await m.stockDetail(code: "033780"))
        #expect(before.row.price == 162_600 && before.quoteDate == nil)
        try await m.refreshDetail(code: "033780")
        let after = try #require(await m.stockDetail(code: "033780"))
        #expect(after.row.price == 159_500 && after.quoteDate == now)
        #expect(after.row.metrics.values[.per] == .value(Decimal(159_500) / 8973))
        #expect(after.row.metrics.values[.pbr] == .value(Decimal(159_500) / 89409))
        #expect(after.row.metrics.values[.dividendYield] == .value(Decimal(6600) / 159_500 * 100))
        #expect(after.row.metrics.values[.marketCap] == .value(165_578))
        #expect(m.watch.isEmpty)
        #expect(await provider.counts == [1, 0])
    }
    @Test func detailRefreshUpdatesTheWatchTab() async throws {
        let m = try await model()
        try await m.toggleWatch(code: "033780")
        try await m.refreshDetail(code: "033780")
        #expect(m.watch.first?.row.price == 159_500 && m.watch.first?.quoteDate == now)
    }
    @Test func detailOfPreferredStockAlsoFetchesTheCommonStock() async throws {
        let provider = FakeProvider(), m = try await model(provider)
        try await m.store.apply(listings: [ktng, listing("033785", preferredOf: "033780")], at: now)
        try await m.refreshDetail(code: "033785")
        #expect(await provider.quoteCalls.sorted() == ["033780", "033785"])
        #expect(await m.stockDetail(code: "033785")?.row.metrics.values[.per] == .value(Decimal(159_500) / 8973))
    }
    @Test func detailFailureKeepsTheListPrice() async throws {
        let provider = FakeProvider(), m = try await model(provider)
        await provider.set(quoteFailures: ["033780"])
        await #expect(throws: KISError.malformedResponse) { try await m.refreshDetail(code: "033780") }
        #expect(await m.stockDetail(code: "033780")?.row.price == 162_600)
    }
    @Test func detailIgnoresAQuoteOlderThanTheList() async throws {
        let m = try await model()
        try await m.store.apply(quote: Quote(code: "033780", price: 1, perShare: PerShare(eps: 1, bps: 1), fetchedAt: now.addingTimeInterval(-3 * 86_400)))
        let detail = try #require(await m.stockDetail(code: "033780"))
        #expect(detail.row.price == 162_600 && detail.quoteDate == nil)
    }
    // 키
    @Test func wrongKeyKeepsThePreviousOne() async throws {
        let m = try await model()
        try await m.saveCredentials(appKey: "good", appSecret: "s")
        #expect(m.hasCredentials)
        await #expect(throws: KISError.invalidCredentials) { try await m.saveCredentials(appKey: "bad", appSecret: "s") }
        #expect(m.hasCredentials)
        #expect(try m.vault.load()?.appKey == "good")
    }
}

final class MemorySecrets: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]
    func read(_ key: String) throws -> String? { lock.withLock { values[key] } }
    func write(_ value: String, for key: String) throws { lock.withLock { values[key] = value } }
    func delete(_ key: String) throws { lock.withLock { values[key] = nil } }
}

/// 키가 "bad"면 거부하고 아니면 토큰을 준다.
struct ReplyTransport: HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let isBad = String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains("bad")
        let body = isBad ? #"{"error_code":"EGW00103"}"# : #"{"access_token":"T","access_token_token_expired":"2026-12-27 09:00:00"}"#
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: isBad ? 403 : 200, httpVersion: nil, headerFields: nil)!)
    }
}
