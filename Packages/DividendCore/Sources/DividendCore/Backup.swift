import Foundation

public struct WatchEntry: Hashable, Codable, Sendable {
    public let code: String
    public var memo: String
    public var targetPrice: Decimal?
    public let createdAt: Date

    public init(code: String, memo: String = "", targetPrice: Decimal? = nil, createdAt: Date = Date()) {
        self.code = code
        self.memo = memo
        self.targetPrice = targetPrice
        self.createdAt = createdAt
    }
}

public struct DividendOverride: Hashable, Codable, Sendable {
    public let code: String
    public let recordDate: DayDate
    public let kind: DividendKind
    public let amount: Decimal
    public let payDate: DayDate?
    /// 사용자가 지급일을 지웠으면 true. 예전 백업 파일에는 없다.
    public let hidesPayDate: Bool?

    public init(code: String, recordDate: DayDate, kind: DividendKind, amount: Decimal, payDate: DayDate?, hidesPayDate: Bool? = nil) {
        self.code = code
        self.recordDate = recordDate
        self.kind = kind
        self.amount = amount
        self.payDate = payDate
        self.hidesPayDate = hidesPayDate
    }
}

public enum BackupError: Error, Equatable { case unsupportedVersion, invalidContent }

/// 내보내기 파일. API 키와 토큰은 넣지 않는다.
public struct BackupFile: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public let version: Int
    public let trades: [TradeEntry]
    public let watchItems: [WatchEntry]
    public let overrides: [DividendOverride]
    public let criteria: ScreenCriteria
    public let taxRate: Decimal

    public init(
        version: Int = currentVersion, trades: [TradeEntry], watchItems: [WatchEntry], overrides: [DividendOverride],
        criteria: ScreenCriteria, taxRate: Decimal
    ) {
        self.version = version
        self.trades = trades
        self.watchItems = watchItems
        self.overrides = overrides
        self.criteria = criteria
        self.taxRate = taxRate
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> BackupFile {
        do { return try JSONDecoder().decode(BackupFile.self, from: data) } catch { throw BackupError.invalidContent }
    }

    /// 파일 전체가 올바른지 확인한다. 가져오기 전에 반드시 부른다.
    public func validate() throws {
        guard version == Self.currentVersion else { throw BackupError.unsupportedVersion }
        guard Set(trades.map(\.id)).count == trades.count, Set(watchItems.map(\.code)).count == watchItems.count,
              Set(overrides.map { "\($0.code)|\($0.recordDate.compact)|\($0.kind)" }).count == overrides.count,
              overrides.allSatisfy({ $0.amount > 0 }), criteria.limits.values.allSatisfy({ $0 >= 0 }), (0...1).contains(taxRate)
        else { throw BackupError.invalidContent }
        for group in Dictionary(grouping: trades, by: \.code).values { _ = try PositionCalculator.position(group) }
    }
}

extension BackupFile {
    /// 확장자를 뺀 파일 이름. 뒤의 숫자는 한국 시각의 연월일시분이다. 예: 배당강아지-2612270005
    public static func fileName(at date: Date) -> String {
        let parts = DayDate.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let digits = [parts.year! % 100, parts.month!, parts.day!, parts.hour!, parts.minute!].map { ($0 < 10 ? "0" : "") + "\($0)" }
        return "배당강아지-" + digits.joined()
    }
}
