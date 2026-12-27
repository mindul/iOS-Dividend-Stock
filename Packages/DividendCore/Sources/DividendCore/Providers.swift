import Foundation

public enum Market: String, Codable, Sendable { case kospi, kosdaq }

public struct StockListing: Hashable, Codable, Sendable {
    public let code, name: String
    public let market: Market
    /// 증권 구분. ST 주식, RT 리츠, IF 인프라펀드, FS 외국주식, DR 예탁증권.
    public let group: String
    public let isPreferred, isSuspended: Bool
    /// 우선주일 때 보통주의 종목코드.
    public let commonCode: String?
    public let basePrice: Decimal
    public let roe: Decimal?
    /// 실적 기준년월. 예: 202609
    public let fiscalMonth: String?
    /// 결산월. 모르면 nil.
    public let settlementMonth: Int?
    /// 지금의 액면가. 무액면이거나 모르면 nil.
    public let faceValue: Decimal?
    /// 억 원 단위.
    public let marketCap: Decimal

    public init(
        code: String, name: String, market: Market, group: String, isPreferred: Bool, isSuspended: Bool, commonCode: String?,
        basePrice: Decimal, roe: Decimal?, fiscalMonth: String?, settlementMonth: Int? = nil, faceValue: Decimal? = nil, marketCap: Decimal
    ) {
        self.code = code
        self.name = name
        self.market = market
        self.group = group
        self.isPreferred = isPreferred
        self.isSuspended = isSuspended
        self.commonCode = commonCode
        self.basePrice = basePrice
        self.roe = roe
        self.fiscalMonth = fiscalMonth
        self.settlementMonth = settlementMonth
        self.faceValue = faceValue
        self.marketCap = marketCap
    }

    public var isScreenable: Bool { !isSuspended && ["ST", "RT", "IF", "FS", "DR"].contains(group) }
}

public struct Quote: Equatable, Codable, Sendable {
    public let code: String
    public let price: Decimal
    public let perShare: PerShare
    /// 억 원.
    public let marketCap: Decimal?
    public let fetchedAt: Date

    public init(code: String, price: Decimal, perShare: PerShare, marketCap: Decimal? = nil, fetchedAt: Date) {
        self.code = code
        self.price = price
        self.perShare = perShare
        self.marketCap = marketCap
        self.fetchedAt = fetchedAt
    }
}

public protocol StockDirectory: Sendable {
    func listings() async throws -> [StockListing]
}

public protocol QuoteProvider: Sendable {
    func quote(code: String) async throws -> Quote
}

public protocol DividendProvider: Sendable {
    func dividends(code: String, from: DayDate, to: DayDate) async throws -> [DividendRecord]
}

extension StockListing {
    /// 네이버증권의 모바일 종목 페이지.
    public var naverURL: URL { URL(string: "https://m.stock.naver.com/domestic/stock")!.appending(path: code) }
}
