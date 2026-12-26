import Charts
import DividendCore
import DividendStore
import SwiftUI

struct MonthlyChart: View {
    let months: [MonthBar]
    @ScaledMetric private var height = 180

    var body: some View {
        Chart(months) { month in
            BarMark(x: .value("월", label(month)), y: .value("금액", number(month.confirmed)))
                .foregroundStyle(by: .value("구분", "확정"))
                .accessibilityLabel("\(month.year)년 \(month.month)월")
                .accessibilityValue("확정 \(Formatting.won(month.confirmed))")
                .accessibilityHidden(month.confirmed == 0)
            BarMark(x: .value("월", label(month)), y: .value("금액", number(month.estimated)))
                .foregroundStyle(by: .value("구분", "추정"))
                .accessibilityLabel("\(month.year)년 \(month.month)월")
                .accessibilityValue("추정 \(Formatting.won(month.estimated))")
                .accessibilityHidden(month.estimated == 0)
        }
        .chartForegroundStyleScale(["확정": Color.accentColor, "추정": Color.accentColor.opacity(0.4)])
        .chartXAxis {
            AxisMarks { value in
                AxisValueLabel { if let text = value.as(String.self) { Text(text.split(separator: "-").last ?? "") } }
            }
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel { if let amount = value.as(Double.self) { Text(short(amount)) } }
            }
        }
        .frame(height: min(height, 280))
        .padding(.vertical, 8)
    }

    /// 13개월이라 같은 달이 두 번 나오므로 연도를 함께 넣어 구분한다.
    private func label(_ month: MonthBar) -> String { "\(month.year)-\(month.month)" }
    private func number(_ value: Decimal) -> Double { NSDecimalNumber(decimal: value).doubleValue }
    private func short(_ value: Double) -> String { value >= 10_000 ? "\((value / 10_000).formatted(.number.precision(.fractionLength(0...1))))만" : "\(Int(value))" }
}
