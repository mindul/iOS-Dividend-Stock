import Foundation

public enum CriterionKind: String, CaseIterable, Codable, CodingKeyRepresentable, Sendable {
    case roe, per, pbr, dividendYield, marketCap

    public var allowsDecimal: Bool { self == .pbr }

    public var title: String {
        switch self {
        case .roe: "ROE"
        case .per: "PER"
        case .pbr: "PBR"
        case .dividendYield: "배당수익률"
        case .marketCap: "시가총액"
        }
    }

    public var suffix: String {
        switch self {
        case .roe, .dividendYield: "% 이상"
        case .per, .pbr: "미만"
        case .marketCap: "억 이상"
        }
    }

    /// 입력값보다 작아야 충족하는 항목인지 여부.
    var isUpperLimit: Bool { self == .per || self == .pbr }
}

public enum CriterionInput: Equatable, Sendable {
    case any, value(Decimal), invalid(String)

    public static func parse(_ text: String, for kind: CriterionKind) -> CriterionInput {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if kind == .marketCap { trimmed = trimmed.replacingOccurrences(of: ",", with: "") }
        if trimmed.isEmpty { return .any }
        let isValid = kind.allowsDecimal
            ? trimmed.wholeMatch(of: /[0-9]{1,9}(\.[0-9]{1,2})?|\.[0-9]{1,2}/) != nil
            : trimmed.wholeMatch(of: /[0-9]{1,9}/) != nil
        guard isValid, let value = Decimal(string: trimmed, locale: Locale(identifier: "en_US_POSIX")) else {
            return .invalid(kind.allowsDecimal ? "소수점 둘째 자리까지 숫자로 입력하세요" : "정수로 입력하세요")
        }
        return .value(value)
    }
}

/// 조회 조건. 들어 있지 않은 항목은 "상관없음"이다.
public struct ScreenCriteria: Equatable, Codable, Sendable {
    public var limits: [CriterionKind: Decimal]

    public init(limits: [CriterionKind: Decimal] = [:]) { self.limits = limits }
}

public enum Verdict: Sendable { case pass, fail, unavailable }

public struct ScreenResult: Sendable {
    public let verdicts: [CriterionKind: Verdict]

    public var passCount: Int { verdicts.values.count { $0 == .pass } }

    public var overall: Verdict {
        if verdicts.values.contains(.fail) { return .fail }
        return verdicts.values.contains(.unavailable) ? .unavailable : .pass
    }
}

extension ScreenCriteria {
    public func evaluate(_ metrics: StockMetrics) -> ScreenResult {
        var verdicts: [CriterionKind: Verdict] = [:]
        for (kind, limit) in limits {
            switch metrics.values[kind] ?? .unavailable {
            case .unavailable: verdicts[kind] = .unavailable
            case .negative: verdicts[kind] = .fail
            case .value(let value): verdicts[kind] = (kind.isUpperLimit ? value < limit : value >= limit) ? .pass : .fail
            }
        }
        return ScreenResult(verdicts: verdicts)
    }
}
