import Foundation

/// 액면가. 액면분할과 병합은 배당 당시와 지금의 액면가를 비교해 알아낸다.
public enum FaceValue {
    /// 원화로 정할 수 있는 액면가. 외국 회사의 액면가처럼 단위가 다를 수 있는 값은 쓰지 않는다.
    static let standard: [Decimal] = [100, 200, 500, 1000, 2500, 5000]

    static func valid(_ value: Decimal?) -> Decimal? { value.flatMap { standard.contains($0) ? $0 : nil } }

    /// 액면가가 없을 때 액면가 대비 배당률(%)로 되짚는다. 배당률은 반올림된 값이라 1% 안에서 맞는 액면가를 고른다.
    static func derived(amount: Decimal, rate: Decimal?) -> Decimal? {
        guard amount > 0, let rate, rate > 0 else { return nil }
        let value = amount / rate * 100
        return standard.first { abs(value - $0) <= $0 / 100 }
    }
}

/// 배당한 뒤에 액면가가 바뀐 기록.
public struct FaceChange: Equatable, Sendable {
    public let from, to: Decimal
    /// 예전 액면가였던 것이 확실한 마지막 날.
    public let lastOldDate: DayDate

    /// `records`는 금액을 맞추지 않은 원래 기록이어야 한다.
    public init?(records: [DividendRecord], current: Decimal?) {
        guard let current = FaceValue.valid(current),
              let old = records.filter({ FaceValue.valid($0.faceValue).map { $0 != current } ?? false }).max(by: { $0.recordDate < $1.recordDate }),
              let from = old.faceValue
        else { return nil }
        self.from = from
        to = current
        lastOldDate = old.recordDate
    }

    public var title: String { from > to ? "액면분할" : "액면병합" }

    /// 바뀌기 전 거래를 지금 주식 수에 맞게 고치는 방법.
    public var advice: String {
        let how = from > to ? "수량은 ×\(from / to), 단가는 ÷\(from / to)" : "수량은 ÷\(to / from), 단가는 ×\(to / from)"
        return "액면가가 \(Formatting.won(from))에서 \(Formatting.won(to))으로 바뀌었습니다. 그 전에 한 거래는 \(how)로 고쳐야 수량, 손익, 배당금이 맞습니다. 이미 고쳤다면 그대로 두세요."
    }

    /// 바뀌기 전에 한 것이 확실한 거래가 있는지 여부.
    public func affects(_ trades: [TradeEntry]) -> Bool { trades.contains { $0.date <= lastOldDate } }
}

extension DividendRecord {
    /// 주당 배당금을 지금 주식 한 주에 맞춘다. 5,000원짜리가 1,000원짜리 5주가 됐다면 주당 배당금은 1/5이다.
    public func adjusted(to current: Decimal?) -> DividendRecord {
        guard let current = FaceValue.valid(current), let old = FaceValue.valid(faceValue), old != current else { return self }
        return DividendRecord(code: code, recordDate: recordDate, kind: kind, amount: amount * current / old, payDate: payDate, faceValue: current)
    }
}
