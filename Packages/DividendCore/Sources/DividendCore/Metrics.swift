import Foundation

public enum MetricValue: Equatable, Sendable {
    case value(Decimal)
    /// 이익이나 자본이 음수라 비율의 의미가 없다.
    case negative
    case unavailable
}

public struct PerShare: Equatable, Codable, Sendable {
    public let eps: Decimal
    public let bps: Decimal

    public init(eps: Decimal, bps: Decimal) {
        self.eps = eps
        self.bps = bps
    }
}

public struct StockMetrics: Sendable {
    public let values: [CriterionKind: MetricValue]
    /// 일시적으로 큰 배당까지 포함한 수익률.
    public let reportedYield: Decimal?
    public let hasOutlier: Bool
    /// 우선주라서 보통주의 실적을 썼는지 여부.
    public let usesCommonStock: Bool
}

public enum MetricsBuilder {
    static func ratio(_ price: Decimal, to base: Decimal?) -> MetricValue {
        guard let base, base != 0, price > 0 else { return .unavailable }
        return base < 0 ? .negative : .value(price / base)
    }

    public static func make(
        price: Decimal, roe: Decimal?, perShare: PerShare?, marketCap: Decimal?, trailing: TrailingDividend, usesCommonStock: Bool
    ) -> StockMetrics {
        func nonZero(_ value: Decimal?) -> MetricValue {
            guard let value, value != 0 else { return .unavailable }
            return .value(value)
        }
        func yield(_ dividend: Decimal) -> Decimal? { price > 0 && dividend > 0 ? dividend / price * 100 : nil }

        return StockMetrics(
            values: [
                .roe: nonZero(roe),
                .per: ratio(price, to: perShare?.eps),
                .pbr: ratio(price, to: perShare?.bps),
                .dividendYield: nonZero(yield(trailing.normalized)),
                .marketCap: nonZero(marketCap),
            ],
            reportedYield: yield(trailing.reported), hasOutlier: trailing.hasOutlier, usesCommonStock: usesCommonStock)
    }
}
