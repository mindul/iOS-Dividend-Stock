import Foundation

public enum DividendKind: String, Codable, Sendable {
    case settlement, interim

    public init(kisName: String) { self = kisName == "결산" ? .settlement : .interim }
}

public enum DividendStatus: Sendable {
    /// 금액과 지급일이 모두 있다.
    case confirmed
    /// 금액은 발표됐지만 지급일이 없다.
    case payDatePending
    /// 금액이 0이다. 배당이 없다는 뜻이 아닐 수 있다.
    case undetermined
}

/// 한 종목 안에서 배당 한 건을 구분하는 값.
public struct DividendKey: Hashable, Sendable {
    public let recordDate: DayDate
    public let kind: DividendKind

    public init(recordDate: DayDate, kind: DividendKind) {
        self.recordDate = recordDate
        self.kind = kind
    }
}

public struct DividendRecord: Hashable, Codable, Sendable {
    public let code: String
    public let recordDate: DayDate
    public let kind: DividendKind
    public let amount: Decimal
    public let payDate: DayDate?
    /// 배당 당시의 액면가. 모르면 nil.
    public let faceValue: Decimal?

    public init(code: String, recordDate: DayDate, kind: DividendKind, amount: Decimal, payDate: DayDate?, faceValue: Decimal? = nil) {
        self.code = code
        self.recordDate = recordDate
        self.kind = kind
        self.amount = amount
        self.payDate = payDate
        self.faceValue = faceValue
    }

    public var key: DividendKey { DividendKey(recordDate: recordDate, kind: kind) }

    public var status: DividendStatus {
        guard amount > 0 else { return .undetermined }
        return payDate == nil ? .payDatePending : .confirmed
    }

    /// 최근 1년 배당을 셀 때 쓰는 날짜.
    public var referenceDate: DayDate { payDate ?? recordDate }
}
