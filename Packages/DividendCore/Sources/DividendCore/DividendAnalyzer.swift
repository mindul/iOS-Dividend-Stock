import Foundation

public struct TrailingDividend: Equatable, Sendable {
    public let reported: Decimal
    /// 일시적으로 큰 배당을 평소 수준으로 바꾼 합계.
    public let normalized: Decimal
    public let hasOutlier: Bool

    public init(reported: Decimal, normalized: Decimal, hasOutlier: Bool) {
        self.reported = reported
        self.normalized = normalized
        self.hasOutlier = hasOutlier
    }
}

public enum DividendAnalyzer {
    public static func trailing(_ records: [DividendRecord], asOf: DayDate) -> TrailingDividend {
        let recent = trailingRecords(records, asOf: asOf)
        let reported = recent.reduce(Decimal(0)) { $0 + $1.amount }
        let normalized = recent.reduce(Decimal(0)) { $0 + normalizedAmount(of: $1, in: records) }
        return TrailingDividend(reported: reported, normalized: normalized, hasOutlier: reported != normalized)
    }

    static func trailingRecords(_ records: [DividendRecord], asOf: DayDate) -> [DividendRecord] {
        let start = asOf.adding(days: -365)
        let paid = records.filter { record in
            guard record.amount > 0, !isPending(record, asOf: asOf) else { return false }
            return record.referenceDate >= start && record.referenceDate < asOf
        }
        // 지급일이 작년보다 앞당겨지면 같은 회차가 1년 안에 두 번 들어온다. 새 회차만 남긴다.
        return paid.filter { old in
            let nextRound = old.recordDate.addingYears(1), tolerance = old.kind == .settlement ? 90 : 20
            return !paid.contains { $0.kind == old.kind && $0.recordDate > old.recordDate && abs(nextRound.days(to: $0.recordDate)) <= tolerance }
        }
    }

    /// 금액은 발표됐지만 아직 지급되지 않은 배당. 기준일에서 180일이 지나면 지급일 정보만 빠진 것으로 본다.
    static func isPending(_ record: DividendRecord, asOf: DayDate) -> Bool {
        record.status == .payDatePending && record.recordDate >= asOf.adding(days: -180)
    }

    /// 같은 종류의 직전 배당(최대 4회) 중앙값의 2배를 넘으면 중앙값을 돌려준다.
    public static func normalizedAmount(of record: DividendRecord, in records: [DividendRecord]) -> Decimal {
        let previous = records
            .filter { $0.amount > 0 && $0.kind == record.kind && $0.recordDate < record.recordDate }
            .sorted { $0.recordDate > $1.recordDate }
            .prefix(4)
            .map(\.amount)
            .sorted()
        guard previous.count >= 2 else { return record.amount }
        let middle = previous.count / 2
        let median = previous.count.isMultiple(of: 2) ? (previous[middle - 1] + previous[middle]) / 2 : previous[middle]
        return record.amount > median * 2 ? median : record.amount
    }
}
