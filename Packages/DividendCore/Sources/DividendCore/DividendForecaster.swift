import Foundation

public struct ExpectedPayment: Hashable, Sendable {
    public let code: String
    public let recordDate: DayDate
    public let kind: DividendKind
    public let payDate: DayDate?
    public let perShare: Decimal
    public let quantity: Int
    public let gross: Decimal
    public let net: Decimal
    public let isEstimated: Bool
    public let isOutlierAdjusted: Bool
    /// 분기배당으로 바꾼 회사라 결산배당을 낮춘 추정.
    public let isSwitchAdjusted: Bool
}

public struct ForecastSummary: Sendable {
    public let payments: [ExpectedPayment]

    public init(payments: [ExpectedPayment]) {
        self.payments = payments.sorted {
            ($0.payDate ?? $0.recordDate, $0.code) < ($1.payDate ?? $1.recordDate, $1.code)
        }
    }

    public var confirmedNet: Decimal { sum { !$0.isEstimated } }
    public var estimatedNet: Decimal { sum(where: \.isEstimated) }
    /// 지급일이 없는 금액. 위의 두 합계에도 들어 있다.
    public var undatedNet: Decimal { sum { $0.payDate == nil } }

    public func net(year: Int, month: Int) -> (confirmed: Decimal, estimated: Decimal) {
        let inMonth = { (payment: ExpectedPayment) in payment.payDate?.year == year && payment.payDate?.month == month }
        return (sum { inMonth($0) && !$0.isEstimated }, sum { inMonth($0) && $0.isEstimated })
    }

    private func sum(where predicate: (ExpectedPayment) -> Bool) -> Decimal {
        payments.reduce(Decimal(0)) { predicate($1) ? $0 + $1.net : $0 }
    }
}

public enum DividendForecaster {
    /// 한 종목의 앞으로 365일 배당을 예상한다. `trades`는 같은 종목의 거래여야 한다.
    public static func forecast(
        records: [DividendRecord], trades: [TradeEntry], asOf: DayDate, taxRate: Decimal, calendar: TradingCalendar
    ) throws -> ForecastSummary {
        let end = asOf.adding(days: 365)
        let announced = records.filter { $0.amount > 0 }

        func payment(_ record: DividendRecord, perShare: Decimal, usual: UsualDividend? = nil) throws -> ExpectedPayment? {
            try Self.payment(
                record, perShare: perShare, usual: usual,
                trades: trades, asOf: asOf, taxRate: taxRate, calendar: calendar)
        }

        let upcoming = announced.filter { record in
            if let payDate = record.payDate { return payDate >= asOf && payDate <= end }
            return DividendAnalyzer.isPending(record, asOf: asOf)
        }
        var payments = try upcoming.compactMap {
            try payment($0, perShare: $0.amount)
        }

        let replaced = replacedSources(in: announced)
        for source in DividendAnalyzer.trailingRecords(records, asOf: asOf) where !replaced.contains(source) {
            let usual = DividendAnalyzer.usualDividend(of: source, in: records, counting: announced)
            let projected = DividendRecord(
                code: source.code, recordDate: source.recordDate.addingYears(1), kind: source.kind,
                amount: usual.amount, payDate: source.payDate?.addingYears(1))
            if let estimate = try payment(projected, perShare: usual.amount, usual: usual) {
                payments.append(estimate)
            }
        }
        return ForecastSummary(payments: payments)
    }

    /// 한 종목에서 지난 365일 동안 받은 배당. 당시 보유 수량으로 계산하고, 오늘 지급분은 예상에 넣는다.
    public static func received(
        records: [DividendRecord], trades: [TradeEntry], asOf: DayDate, taxRate: Decimal, calendar: TradingCalendar
    ) throws -> ForecastSummary {
        let start = asOf.adding(days: -365)
        return ForecastSummary(payments: try records
            .filter { $0.amount > 0 && !DividendAnalyzer.isPending($0, asOf: asOf) && $0.referenceDate >= start && $0.referenceDate < asOf }
            .compactMap {
                try payment($0, perShare: $0.amount, trades: trades, asOf: asOf, taxRate: taxRate, calendar: calendar)
            })
    }

    /// `usual`은 추정일 때만 준다.
    private static func payment(
        _ record: DividendRecord, perShare: Decimal, usual: UsualDividend? = nil,
        trades: [TradeEntry], asOf: DayDate, taxRate: Decimal, calendar: TradingCalendar
    ) throws -> ExpectedPayment? {
        let lastBuy = calendar.lastBuyDate(recordDate: record.recordDate)
        let quantity = try PositionCalculator.position(trades, asOf: min(lastBuy, asOf)).quantity
        guard quantity > 0 else { return nil }
        let gross = perShare * Decimal(quantity)
        return ExpectedPayment(
            code: record.code, recordDate: record.recordDate, kind: record.kind, payDate: record.payDate, perShare: perShare,
            quantity: quantity, gross: gross, net: afterTax(gross, rate: taxRate),
            isEstimated: usual != nil, isOutlierAdjusted: usual?.isOutlier ?? false, isSwitchAdjusted: usual?.isQuarterlySwitch ?? false)
    }

    /// 1년 뒤 회차가 이미 발표된 배당을 찾는다.
    /// 오래된 배당까지 모두 짝지어야, 발표된 회차가 바로 다음 분기의 추정을 지우지 않는다.
    private static func replacedSources(in announced: [DividendRecord]) -> Set<DividendRecord> {
        var pairs: [(distance: Int, source: DividendRecord, target: DividendRecord)] = []
        for source in announced {
            let projectedDate = source.recordDate.addingYears(1)
            for target in announced where target.kind == source.kind && target != source {
                let distance = abs(projectedDate.days(to: target.recordDate))
                if distance <= 90 { pairs.append((distance, source, target)) }
            }
        }
        pairs.sort { ($0.distance, $0.source.recordDate) < ($1.distance, $1.source.recordDate) }
        var sources: Set<DividendRecord> = []
        var targets: Set<DividendRecord> = []
        for pair in pairs where !sources.contains(pair.source) && !targets.contains(pair.target) {
            sources.insert(pair.source)
            targets.insert(pair.target)
        }
        return sources
    }

    static func afterTax(_ gross: Decimal, rate: Decimal) -> Decimal {
        var value = gross * (1 - rate)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 0, .down)
        return rounded
    }
}
