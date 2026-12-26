import DividendCore
import Foundation
import Testing
@testable import DividendStore

@MainActor @Suite struct BackupSafetyTests {
    let defaults = UserDefaults(suiteName: UUID().uuidString)!

    func model() async throws -> AppModel {
        let store = try makeStore(), provider = FakeProvider(stocks: [ktng])
        try await store.apply(listings: [ktng], at: now)
        let secrets = MemorySecrets(), vault = CredentialVault(store: secrets)
        return AppModel(
            store: store, refresher: RefreshService(store: store, directory: provider, quotes: provider, dividends: provider, now: { now }),
            sync: ScreenerSync(store: store, directory: provider, quotes: provider, dividends: provider, now: { now }),
            vault: vault, tokens: KISTokenProvider(vault: vault, store: secrets, transport: ReplyTransport(), now: { now }),
            calendar: try .bundled(), defaults: defaults, now: { now })
    }
    func file(_ trades: [TradeEntry], taxRate: Decimal = 0) throws -> Data {
        try BackupFile(trades: trades, watchItems: [], overrides: [], criteria: ScreenCriteria(), taxRate: taxRate).encoded()
    }

    @Test func importKeepsThePreviousRecords() async throws {
        let m = try await model()
        #expect(m.previousRecords == nil)
        try await m.saveTrade(trade(.buy, "20260105", 10))
        try await m.importBackup(file([trade(.buy, "20260105", 3)]))
        #expect(m.holdings.first?.position.quantity == 3)
        let kept = try #require(m.previousRecords)
        #expect(kept.savedAt == now)
        // 되돌린 뒤에는 방금 바뀐 기록이 보관되어 다시 돌아갈 수 있다.
        try await m.importBackup(kept.data)
        #expect(m.holdings.first?.position.quantity == 10)
        #expect(m.taxPercent == Decimal(string: "15.4"))
        try await m.importBackup(#require(m.previousRecords).data)
        #expect(m.holdings.first?.position.quantity == 3)
    }
    @Test func previousRecordsSurviveRelaunch() async throws {
        let m = try await model()
        try await m.saveTrade(trade(.buy, "20260105", 10))
        try await m.importBackup(file([]))
        #expect(try await model().previousRecords == m.previousRecords)
    }
    @Test func failedImportKeepsTheOlderCopy() async throws {
        let m = try await model()
        try await m.saveTrade(trade(.buy, "20260105", 10))
        try await m.importBackup(file([trade(.buy, "20260105", 3)]))
        let kept = m.previousRecords
        await #expect(throws: PositionError.self) { try await m.importBackup(file([trade(.sell, "20260105", 3)])) }
        await #expect(throws: BackupError.self) { try await m.importBackup(Data("{}".utf8)) }
        #expect(m.previousRecords == kept)
        #expect(m.holdings.first?.position.quantity == 3)
    }
    @Test func emptyRecordsDoNotReplaceTheKeptCopy() async throws {
        let m = try await model()
        try await m.importBackup(file([]))
        #expect(m.previousRecords == nil)
        try await m.saveTrade(trade(.buy, "20260105", 10))
        try await m.importBackup(file([]))
        let kept = m.previousRecords
        try await m.importBackup(file([trade(.buy, "20260105", 3)]))
        #expect(kept != nil && m.previousRecords == kept)
    }
    @Test func fileErrorsAreExplained() {
        #expect(ErrorText.describeFile(CocoaError(.userCancelled)) == nil)
        #expect(ErrorText.describeFile(CocoaError(.fileWriteOutOfSpace)) == "저장 공간이 부족해 파일을 저장하지 못했습니다.")
        #expect(ErrorText.describeFile(CocoaError(.fileWriteNoPermission)) == "파일을 저장하거나 읽지 못했습니다. 다른 위치를 골라 다시 시도하세요.")
        #expect(ErrorText.describeFile(BackupError.invalidContent) == "백업 파일이 올바르지 않습니다.")
        #expect(ErrorText.describeFile(PositionError.invalidQuantity) == "수량은 1주 이상이어야 합니다.")
    }
}

@Suite struct HoldingTotalTests {
    func row(_ code: String, _ quantity: Int, _ average: Decimal, price: Decimal?) -> HoldingRow {
        HoldingRow(listing: listing(code), position: Position(quantity: quantity, averagePrice: average), price: price, quoteDate: nil, yieldOnCost: nil)
    }
    @Test func addsUpEveryHolding() throws {
        let total = try #require(HoldingTotal([row("000001", 10, 100, price: 150), row("000002", 5, 200, price: 100)]))
        #expect(total.cost == 2000 && total.value == 2000 && total.profit == 0 && total.profitRate == 0)
        #expect(total.unpricedCount == 0)
        #expect(HoldingTotal([]) == nil)
    }
    @Test func unpricedHoldingsAreLeftOutOfTheProfit() throws {
        let total = try #require(HoldingTotal([row("000001", 10, 100, price: 150), row("000002", 5, 200, price: nil)]))
        #expect(total.cost == 2000 && total.value == 1500 && total.profit == 500 && total.profitRate == 50)
        #expect(total.unpricedCount == 1)
        let none = try #require(HoldingTotal([row("000002", 5, 200, price: nil)]))
        #expect(none.cost == 1000 && none.value == nil && none.profit == nil && none.profitRate == nil)
    }
    /// 평균 단가가 나누어떨어지지 않아도 1원이 모자라 보이면 안 된다.
    @Test func roundsRepeatingAverages() throws {
        let total = try #require(HoldingTotal([row("000001", 3, Decimal(1000) / 3, price: 400)]))
        #expect(total.cost == 1000 && total.profit == 200)
    }
    @Test func freeSharesHaveNoRate() throws {
        let total = try #require(HoldingTotal([row("000001", 3, 0, price: 400)]))
        #expect(total.profit == 1200 && total.profitRate == nil)
    }
}
