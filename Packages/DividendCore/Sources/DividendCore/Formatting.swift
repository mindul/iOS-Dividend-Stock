import Foundation

public enum Formatting {
    private static func number(_ value: Decimal, digits: Int) -> String {
        value.formatted(
            .number.precision(.fractionLength(digits)).rounded(rule: .towardZero).grouping(.automatic).locale(Locale(identifier: "ko_KR")))
    }

    public static func won(_ value: Decimal) -> String { number(value, digits: 0) + "원" }

    /// 색을 구분하지 못해도 알 수 있게 기호를 붙인다.
    public static func signedWon(_ value: Decimal) -> String {
        value == 0 ? "0원" : (value > 0 ? "▲ " : "▼ ") + won(abs(value))
    }

    /// 기준을 넘지 못한 값이 넘은 것처럼 보이지 않도록 버림한다.
    public static func percent(_ value: Decimal) -> String { number(value, digits: 1) + "%" }

    public static func metric(_ value: MetricValue, kind: CriterionKind) -> String {
        switch value {
        case .unavailable: "–"
        case .negative: "적자"
        case .value(let amount):
            switch kind {
            case .roe, .dividendYield: percent(amount)
            case .per: number(amount, digits: 1)
            case .pbr: number(amount, digits: 2)
            case .marketCap: number(amount, digits: 0) + "억"
            }
        }
    }

    public static func day(_ day: DayDate) -> String { "\(day.year). \(day.month). \(day.day)." }

    public static func shortDay(_ day: DayDate) -> String { "\(day.month)월 \(day.day)일" }
}

/// 사용자가 입력한 숫자를 읽는다. 천 단위 쉼표는 무시한다.
public enum NumberInput {
    public static func decimal(_ text: String) -> Decimal? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "")
        guard cleaned.wholeMatch(of: /[0-9]{1,13}(\.[0-9]{1,4})?/) != nil else { return nil }
        return Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX"))
    }

    public static func quantity(_ text: String) -> Int? {
        guard let value = decimal(text), let quantity = Int("\(value)"), quantity > 0 else { return nil }
        return quantity
    }
}
