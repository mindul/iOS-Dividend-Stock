import DividendCore
import Foundation
import SwiftData
@testable import DividendStore

let now = Date(timeIntervalSince1970: 1_798_243_200) // 2026-12-26 09:00 KST
let today = DayDate.today(now: now)
func day(_ text: String) -> DayDate { DayDate(parsing: text)! }

func makeStore() throws -> MarketStore { MarketStore(modelContainer: try MarketStore.makeContainer(inMemory: true)) }

func listing(_ code: String, name: String? = nil, preferredOf common: String? = nil, price: Decimal = 10_000,
             roe: Decimal? = 12, group: String = "ST", cap: Decimal = 1000, face: Decimal? = nil) -> StockListing {
    StockListing(code: code, name: name ?? "종목\(code)", market: .kospi, group: group, isPreferred: common != nil, isSuspended: false,
                 commonCode: common, basePrice: price, roe: common == nil ? roe : nil, fiscalMonth: common == nil ? "202609" : nil, settlementMonth: 12, faceValue: face, marketCap: cap)
}
let ktng = listing("033780", name: "KT&G", price: 162_600, roe: Decimal(string: "12.13"))

func dividend(_ code: String, _ date: String, _ kind: DividendKind, _ amount: Decimal, _ pay: String) -> DividendRecord {
    DividendRecord(code: code, recordDate: day(date), kind: kind, amount: amount, payDate: DayDate(parsing: pay))
}
let ktngDividends = [
    dividend("033780", "20261231", .settlement, 0, ""), dividend("033780", "20260821", .interim, 2000, "20260907"),
    dividend("033780", "20260227", .settlement, 4600, "20260427"),
]
func trade(_ side: TradeSide, _ date: String, _ quantity: Int, _ price: Decimal = 100_000, code: String = "033780") -> TradeEntry {
    TradeEntry(code: code, side: side, date: day(date), quantity: quantity, price: price)
}

/// 호출을 기록하는 가짜 데이터 공급자.
actor FakeProvider: QuoteProvider, DividendProvider, StockDirectory {
    var stocks: [StockListing]
    var listingError: (any Error)?
    var failures: [String: any Error] = [:]
    var payers: Set<String>
    private(set) var quoteCalls: [String] = []
    private(set) var dividendCalls: [String] = []
    private(set) var listingCalls = 0
    private var onDividend: (@Sendable (Int) -> Void)?

    init(stocks: [StockListing] = [], payers: Set<String> = []) {
        self.stocks = stocks
        self.payers = payers
    }
    func set(stocks: [StockListing]) { self.stocks = stocks }
    func set(listingError: (any Error)?) { self.listingError = listingError }
    private var quoteFailures: Set<String> = []
    func set(quoteFailures: Set<String>) { self.quoteFailures = quoteFailures }
    func set(failures: [String: any Error]) { self.failures = failures }
    func set(onDividend: (@Sendable (Int) -> Void)?) { self.onDividend = onDividend }
    /// [시세 호출 수, 배당 호출 수]
    var counts: [Int] { [quoteCalls.count, dividendCalls.count] }
    private var quoteDelay: Duration?
    func set(quoteDelay: Duration) { self.quoteDelay = quoteDelay }
    func resetCalls() { quoteCalls = []; dividendCalls = []; listingCalls = 0 }

    func listings() async throws -> [StockListing] {
        listingCalls += 1
        if let listingError { throw listingError }
        return stocks
    }
    func quote(code: String) async throws -> Quote {
        quoteCalls.append(code)
        if let quoteDelay { try await Task.sleep(for: quoteDelay) }
        if quoteFailures.contains(code) { throw KISError.malformedResponse }
        if let error = failures[code] { throw error }
        return Quote(code: code, price: 159_500, perShare: PerShare(eps: 8973, bps: 89409), marketCap: 165_578, fetchedAt: now)
    }
    func dividends(code: String, from: DayDate, to: DayDate) async throws -> [DividendRecord] {
        try Task.checkCancellation()
        dividendCalls.append(code)
        onDividend?(dividendCalls.count)
        if let error = failures[code] { throw error }
        return payers.contains(code) ? [dividend(code, "20260630", .interim, 500, "20260828")] : []
    }
}
