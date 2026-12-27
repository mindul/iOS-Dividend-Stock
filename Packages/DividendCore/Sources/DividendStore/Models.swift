import DividendCore
import Foundation
import SwiftData

// 날짜는 정렬할 수 있는 `yyyyMMdd` 문자열로 저장한다.

@Model final class StockEntity {
    @Attribute(.unique) var code: String
    var name: String
    var market: String
    var group: String
    var isPreferred: Bool
    var isSuspended: Bool
    var commonCode: String?
    var basePrice: Decimal
    var roe: Decimal?
    var fiscalMonth: String?
    var marketCap: Decimal
    var isListed = true
    var dividendsFetchedAt: Date?
    var eps: Decimal?
    var bps: Decimal?
    var perShareFetchedAt: Date?
    var settlementMonth: Int?
    var faceValue: Decimal?

    init(_ listing: StockListing) {
        code = listing.code
        name = listing.name
        market = listing.market.rawValue
        group = listing.group
        isPreferred = listing.isPreferred
        isSuspended = listing.isSuspended
        commonCode = listing.commonCode
        basePrice = listing.basePrice
        roe = listing.roe
        fiscalMonth = listing.fiscalMonth
        settlementMonth = listing.settlementMonth
        faceValue = listing.faceValue
        marketCap = listing.marketCap
    }

    func update(_ listing: StockListing) {
        name = listing.name
        market = listing.market.rawValue
        group = listing.group
        isPreferred = listing.isPreferred
        isSuspended = listing.isSuspended
        commonCode = listing.commonCode
        basePrice = listing.basePrice
        roe = listing.roe
        fiscalMonth = listing.fiscalMonth
        settlementMonth = listing.settlementMonth
        faceValue = listing.faceValue
        marketCap = listing.marketCap
        isListed = true
    }

    var listing: StockListing {
        StockListing(
            code: code, name: name, market: Market(rawValue: market) ?? .kospi, group: group, isPreferred: isPreferred,
            isSuspended: isSuspended, commonCode: commonCode, basePrice: basePrice, roe: roe, fiscalMonth: fiscalMonth,
            settlementMonth: settlementMonth, faceValue: faceValue, marketCap: marketCap)
    }
}

/// DART에서 받은 최근 1년 실적. 자료가 없는 종목도 다시 묻지 않도록 받은 시각을 남긴다.
@Model final class FinancialsEntity {
    @Attribute(.unique) var code: String
    var netIncome: Decimal?
    var equity: Decimal?
    var previousEquity: Decimal?
    var month: String?
    var fetchedAt: Date

    init(code: String, fetchedAt: Date) {
        self.code = code
        self.fetchedAt = fetchedAt
    }

    var financials: Financials? {
        get {
            guard let netIncome, let equity, let month else { return nil }
            return Financials(netIncome: netIncome, equity: equity, previousEquity: previousEquity, month: month)
        }
        set {
            netIncome = newValue?.netIncome
            equity = newValue?.equity
            previousEquity = newValue?.previousEquity
            month = newValue?.month
        }
    }
}

@Model final class DividendEntity {
    #Index<DividendEntity>([\.code])
    @Attribute(.unique) var key: String
    var code: String
    var recordDate: String
    var kind: String
    var apiAmount: Decimal?
    var apiPayDate: String?
    var faceValue: Decimal?
    var overrideAmount: Decimal?
    var overridePayDate: String?
    /// 받은 지급일이 있어도 쓰지 않는다. 사용자가 지급일을 지운 경우다.
    var hidesPayDate = false

    init(code: String, recordDate: DayDate, kind: DividendKind) {
        key = Self.key(code, recordDate, kind)
        self.code = code
        self.recordDate = recordDate.compact
        self.kind = kind.rawValue
    }

    static func key(_ code: String, _ date: DayDate, _ kind: DividendKind) -> String { "\(code)|\(date.compact)|\(kind.rawValue)" }

    /// 발표된 금액 그대로의 기록. 계산에는 `adjusted(to:)`로 액면분할을 맞춘 값을 쓴다.
    var record: DividendRecord? {
        guard let date = DayDate(parsing: recordDate), let kind = DividendKind(rawValue: kind), let amount = overrideAmount ?? apiAmount else { return nil }
        return DividendRecord(code: code, recordDate: date, kind: kind, amount: amount, payDate: (overridePayDate ?? (hidesPayDate ? nil : apiPayDate)).flatMap(DayDate.init(parsing:)), faceValue: faceValue)
    }
}

@Model final class QuoteEntity {
    @Attribute(.unique) var code: String
    var price: Decimal
    var eps: Decimal
    var bps: Decimal
    var marketCap: Decimal?
    var fetchedAt: Date

    init(_ quote: Quote) {
        code = quote.code
        price = quote.price
        eps = quote.perShare.eps
        bps = quote.perShare.bps
        marketCap = quote.marketCap
        fetchedAt = quote.fetchedAt
    }
}

@Model final class TradeEntity {
    #Index<TradeEntity>([\.code])
    @Attribute(.unique) var id: UUID
    var code: String
    var side: String
    var date: String
    var quantity: Int
    var price: Decimal
    var memo: String?

    init(_ entry: TradeEntry) {
        id = entry.id
        code = entry.code
        side = entry.side.rawValue
        date = entry.date.compact
        quantity = entry.quantity
        price = entry.price
        memo = entry.memo
    }

    func update(_ entry: TradeEntry) {
        code = entry.code
        side = entry.side.rawValue
        date = entry.date.compact
        quantity = entry.quantity
        price = entry.price
        memo = entry.memo
    }

    var entry: TradeEntry? {
        guard let side = TradeSide(rawValue: side), let date = DayDate(parsing: date) else { return nil }
        return TradeEntry(id: id, code: code, side: side, date: date, quantity: quantity, price: price, memo: memo)
    }
}

@Model final class WatchItemEntity {
    @Attribute(.unique) var code: String
    var memo: String
    var targetPrice: Decimal?
    var createdAt: Date

    init(_ entry: WatchEntry) {
        code = entry.code
        memo = entry.memo
        targetPrice = entry.targetPrice
        createdAt = entry.createdAt
    }

    var entry: WatchEntry { WatchEntry(code: code, memo: memo, targetPrice: targetPrice, createdAt: createdAt) }
}

@Model final class CriteriaEntity {
    @Attribute(.unique) var kind: String
    var limit: Decimal

    init(kind: CriterionKind, limit: Decimal) {
        self.kind = kind.rawValue
        self.limit = limit
    }
}

@Model final class SyncStateEntity {
    @Attribute(.unique) var key: String
    var date: Date

    init(key: String, date: Date) {
        self.key = key
        self.date = date
    }
}
