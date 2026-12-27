import Foundation

public struct TrailingDividend: Equatable, Sendable {
    public let reported: Decimal
    /// 일시적으로 큰 배당과 분기배당 전환 전의 결산배당을 평소 수준으로 바꾼 합계.
    public let normalized: Decimal
    public let hasOutlier: Bool
    /// 결산배당만 하던 회사가 분기배당으로 바꿔 결산배당을 낮췄는지 여부.
    public let hasQuarterlySwitch: Bool

    public init(reported: Decimal, normalized: Decimal, hasOutlier: Bool, hasQuarterlySwitch: Bool = false) {
        self.reported = reported
        self.normalized = normalized
        self.hasOutlier = hasOutlier
        self.hasQuarterlySwitch = hasQuarterlySwitch
    }
}

/// 앞으로 반복될 만한 금액으로 바꾼 배당.
struct UsualDividend {
    let amount: Decimal
    let isOutlier, isQuarterlySwitch: Bool
}

public enum DividendAnalyzer {
    public static func trailing(_ records: [DividendRecord], asOf: DayDate) -> TrailingDividend {
        let recent = trailingRecords(records, asOf: asOf)
        let reported = recent.reduce(Decimal(0)) { $0 + $1.amount }
        let usual = recent.map { usualDividend(of: $0, in: records, counting: recent) }
        return TrailingDividend(
            reported: reported, normalized: usual.reduce(Decimal(0)) { $0 + $1.amount },
            hasOutlier: usual.contains(where: \.isOutlier), hasQuarterlySwitch: usual.contains(where: \.isQuarterlySwitch))
    }

    /// `counted`는 이 배당과 함께 더하는 배당이다. 전환 전 결산배당에서 그 안의 분기배당만큼 뺀다.
    static func usualDividend(of record: DividendRecord, in records: [DividendRecord], counting counted: [DividendRecord]) -> UsualDividend {
        let normalized = normalizedAmount(of: record, in: records)
        let amount = settlementAfterSwitch(record, amount: normalized, in: records, counting: counted)
        return UsualDividend(amount: amount, isOutlier: normalized != record.amount, isQuarterlySwitch: amount != normalized)
    }

    /// 결산배당만 하던 회사가 분기배당을 시작하면 1년 총액은 그대로이고 나눠 주는 횟수만 늘었다고 본다.
    /// 예전 결산배당에서 이미 분기로 나눠 준 금액을 빼되, 분기배당 한 번보다 작게 만들지는 않는다.
    private static func settlementAfterSwitch(
        _ record: DividendRecord, amount: Decimal, in records: [DividendRecord], counting counted: [DividendRecord]
    ) -> Decimal {
        guard record.kind == .settlement else { return amount }
        let start = record.recordDate.addingYears(-1), end = record.recordDate.addingYears(1)
        func isFollowing(_ other: DividendRecord) -> Bool {
            other.kind == .interim && other.amount > 0 && other.recordDate >= record.recordDate && other.recordDate < end
        }
        let following = records.filter(isFollowing)
        // 한 번뿐이면 결산배당은 그대로 두고 반기배당을 더한 것일 수 있다.
        guard following.count >= 2,
              !records.contains(where: { $0.kind == .interim && $0.recordDate > start && $0.recordDate < record.recordDate })
        else { return amount }
        let paid = counted.filter(isFollowing).reduce(Decimal(0)) { $0 + normalizedAmount(of: $1, in: records) }
        return min(amount, max(amount - paid, median(following.map(\.amount))))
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
        guard previous.count >= 2 else { return record.amount }
        let median = median(previous)
        return record.amount > median * 2 ? median : record.amount
    }

    private static func median(_ amounts: [Decimal]) -> Decimal {
        let sorted = amounts.sorted(), middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}
