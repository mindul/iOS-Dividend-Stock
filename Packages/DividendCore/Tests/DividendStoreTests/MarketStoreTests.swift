import DividendCore
import Foundation
import Testing
@testable import DividendStore

@Suite struct MarketStoreTests {
    @Test func overrideSurvivesRefresh() async throws {
        let s = try makeStore()
        try await s.apply(dividends: ktngDividends, for: "033780", fetchedAt: now)
        try await s.setOverride(code: "033780", recordDate: day("20260821"), kind: .interim, amount: 2100, payDate: day("20260907"))
        try await s.apply(dividends: ktngDividends, for: "033780", fetchedAt: now)
        let r = try #require(try await s.dividendRecords(code: "033780").first { $0.recordDate == day("20260821") })
        #expect(r.amount == 2100 && r.payDate == day("20260907"))
        try await s.setOverride(code: "033780", recordDate: day("20260821"), kind: .interim, amount: nil, payDate: nil)
        #expect(try await s.dividendRecords(code: "033780").contains { $0.amount == 2000 })
    }
    @Test func removedPayDateStaysRemoved() async throws {
        let s = try makeStore()
        try await s.apply(dividends: ktngDividends, for: "033780", fetchedAt: now)
        try await s.setOverride(code: "033780", recordDate: day("20260821"), kind: .interim, amount: 2100, payDate: nil)
        try await s.apply(dividends: ktngDividends, for: "033780", fetchedAt: now)
        let r = try #require(try await s.dividendRecords(code: "033780").first { $0.amount == 2100 })
        #expect(r.payDate == nil)
        let backup = try await s.exportBackup(taxRate: 0), other = try makeStore()
        try await other.apply(dividends: ktngDividends, for: "033780", fetchedAt: now)
        try await other.importBackup(BackupFile.decode(backup.encoded()))
        let restored = try #require(try await other.dividendRecords(code: "033780").first { $0.amount == 2100 })
        #expect(restored.payDate == nil)
    }
    @Test func payDatePublishedAfterOverrideIsUsed() async throws {
        let s = try makeStore()
        try await s.apply(dividends: ktngDividends, for: "033780", fetchedAt: now)
        try await s.setOverride(code: "033780", recordDate: day("20261231"), kind: .settlement, amount: 4800, payDate: nil)
        try await s.apply(dividends: [dividend("033780", "20261231", .settlement, 4800, "20270427")], for: "033780", fetchedAt: now)
        #expect(try await s.dividendRecords(code: "033780").first { $0.recordDate == day("20261231") }?.payDate == day("20270427"))
    }
    @Test func overrideMarksOnlyItsOwnKind() async throws {
        let s = try makeStore()
        let pair = [dividend("1", "20260630", .settlement, 100, "20260801"), dividend("1", "20260630", .interim, 50, "20260801")]
        try await s.apply(dividends: pair, for: "1", fetchedAt: now)
        try await s.setOverride(code: "1", recordDate: day("20260630"), kind: .interim, amount: 60, payDate: day("20260801"))
        #expect(try await s.overriddenKeys(code: "1") == [pair[1].key])
    }
    @Test func largeDropInListingsIsRejected() async throws {
        let s = try makeStore(), many = (100_000..<101_200).map { listing("\($0)") }
        try await s.apply(listings: many, at: now)
        await #expect(throws: MasterFileError.tooFewListings) { try await s.apply(listings: Array(many.prefix(900)), at: now) }
        #expect(try await s.isListed(code: "101199"))
        try await s.apply(listings: Array(many.prefix(1_190)), at: now)
        #expect(try await !s.isListed(code: "101199"))
    }
    @Test func vanishedRowsAreRemovedUnlessOverridden() async throws {
        let s = try makeStore()
        try await s.apply(dividends: ktngDividends, for: "033780", fetchedAt: now)
        try await s.setOverride(code: "033780", recordDate: day("20260821"), kind: .interim, amount: 2100, payDate: day("20260908"))
        try await s.apply(dividends: [ktngDividends[2]], for: "033780", fetchedAt: now)
        let r = try await s.dividendRecords(code: "033780")
        #expect(Set(r.map(\.amount)) == [2100, 4600])
    }
    @Test func deletingCoveringBuyIsRejected() async throws {
        let s = try makeStore(), first = trade(.buy, "20260105", 10)
        try await s.saveTrade(first)
        try await s.saveTrade(trade(.sell, "20260301", 5))
        await #expect(throws: PositionError.oversold(on: day("20260301"))) { try await s.deleteTrade(id: first.id) }
        #expect(try await s.trades(code: "033780").count == 2)
    }
    @Test func editingBuyBelowSoldQuantityIsRejected() async throws {
        let s = try makeStore(), first = trade(.buy, "20260105", 10)
        try await s.saveTrade(first)
        try await s.saveTrade(trade(.sell, "20260301", 5))
        let smaller = TradeEntry(id: first.id, code: first.code, side: .buy, date: first.date, quantity: 3, price: first.price)
        await #expect(throws: PositionError.oversold(on: day("20260301"))) { try await s.saveTrade(smaller) }
        #expect(try await s.trades(code: "033780").contains(first))
    }
    @Test func editingReplacesTheSameTrade() async throws {
        let s = try makeStore(), first = trade(.buy, "20260105", 10)
        try await s.saveTrade(first)
        let edited = TradeEntry(id: first.id, code: first.code, side: .buy, date: first.date, quantity: 12, price: 90_000, memo: "수정")
        try await s.saveTrade(edited)
        #expect(try await s.trades(code: nil) == [edited])
    }
    @Test func delistedStockKeepsRecords() async throws {
        let s = try makeStore()
        try await s.apply(listings: [ktng, listing("000001")], at: now)
        try await s.saveTrade(trade(.buy, "20260105", 10))
        try await s.saveWatch(WatchEntry(code: "033780", createdAt: now))
        try await s.apply(listings: [listing("000001")], at: now)
        #expect(try await s.isListed(code: "033780") == false)
        #expect(try await s.listing(code: "033780")?.name == "KT&G")
        #expect(try await s.trades(code: nil).count == 1)
        #expect(try await s.watchRows(asOf: today).count == 1)
        #expect(try await s.search("KT").isEmpty)
    }
    @Test func searchByNameAndCode() async throws {
        let s = try makeStore()
        try await s.apply(listings: [ktng, listing("000001", name: "가나금융"), listing("000002", name: "나라가나")], at: now)
        #expect(try await s.search("kt").map(\.code) == ["033780"])
        #expect(try await s.search("0337").map(\.code) == ["033780"])
        #expect(try await s.search("가나").map(\.name) == ["가나금융", "나라가나"])
        #expect(try await s.search(" ").isEmpty)
    }
    @Test func criteriaRoundTrip() async throws {
        let s = try makeStore()
        #expect(try await s.criteria() == ScreenCriteria())
        let c = ScreenCriteria(limits: [.pbr: Decimal(string: "0.85")!, .roe: 10])
        try await s.saveCriteria(c)
        #expect(try await s.criteria() == c)
        try await s.saveCriteria(ScreenCriteria(limits: [.per: 20]))
        #expect(try await s.criteria() == ScreenCriteria(limits: [.per: 20]))
    }
    @Test func savingWatchTwiceKeepsOne() async throws {
        let s = try makeStore()
        try await s.saveWatch(WatchEntry(code: "033780", createdAt: now))
        try await s.saveWatch(WatchEntry(code: "033780", memo: "메모", targetPrice: 150_000, createdAt: now))
        #expect(try await s.watchEntries().map(\.memo) == ["메모"])
        try await s.deleteWatch(code: "033780")
        #expect(try await s.watchEntries().isEmpty)
    }
    func screenedStore() async throws -> MarketStore {
        let s = try makeStore()
        try await s.apply(listings: [ktng, listing("033785", name: "KT&G우", preferredOf: "033780", price: 100_000), listing("000002"),
                                     listing("000003", group: "EF")], at: now)
        try await s.apply(dividends: ktngDividends, for: "033780", fetchedAt: now)
        try await s.apply(dividends: [dividend("033785", "20260227", .settlement, 6000, "20260427")], for: "033785", fetchedAt: now)
        try await s.apply(dividends: [], for: "000002", fetchedAt: now)
        try await s.apply(dividends: [dividend("000003", "20260227", .settlement, 100, "20260427")], for: "000003", fetchedAt: now)
        try await s.apply(perShare: PerShare(eps: 8973, bps: 89409), for: "033780", fetchedAt: now)
        return s
    }
    @Test func screenUsesMasterPriceAndCommonStock() async throws {
        let out = try await screenedStore().screen(ScreenCriteria(limits: [.roe: 10, .per: 20]), asOf: today)
        #expect(Set(out.matches.map(\.id)) == ["033780", "033785"])
        let k = try #require(out.matches.first { $0.id == "033780" }), p = try #require(out.matches.first { $0.id == "033785" })
        #expect(k.price == 162_600 && !k.metrics.usesCommonStock && k.roeFiscalMonth == "202609")
        #expect(p.metrics.usesCommonStock && p.metrics.values[.roe] == .value(Decimal(string: "12.13")!))
        #expect(p.metrics.values[.per] == .value(100_000 / Decimal(8973)))
    }
    @Test func emptyCriteriaListsAllPayers() async throws {
        let out = try await screenedStore().screen(ScreenCriteria(), asOf: today)
        #expect(Set(out.matches.map(\.id)) == ["033780", "033785"])
        #expect(out.unavailable.isEmpty)
    }
    @Test func missingValuesAreListedSeparately() async throws {
        let s = try makeStore()
        try await s.apply(listings: [listing("088980", roe: nil, group: "IF")], at: now)
        try await s.apply(dividends: [dividend("088980", "20260630", .interim, 350, "20260828")], for: "088980", fetchedAt: now)
        let out = try await s.screen(ScreenCriteria(limits: [.per: 20]), asOf: today)
        #expect(out.matches.isEmpty && out.unavailable.map(\.id) == ["088980"])
    }
}
