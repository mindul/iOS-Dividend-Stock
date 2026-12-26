import Foundation
import Testing
@testable import DividendCore

@Suite struct CriteriaTests {
    @Test func blankMeansAny() {
        for kind in CriterionKind.allCases { #expect(CriterionInput.parse("  ", for: kind) == .any) }
    }
    @Test func integersAreTrimmed() { #expect(CriterionInput.parse(" 10 ", for: .roe) == .value(10)) }
    @Test func pbrAcceptsDecimals() {
        #expect(CriterionInput.parse("0.85", for: .pbr) == .value(Decimal(string: "0.85")!))
        #expect(CriterionInput.parse(".5", for: .pbr) == .value(Decimal(string: "0.5")!))
        #expect(CriterionInput.parse("1", for: .pbr) == .value(1))
    }
    @Test(arguments: [("10.5", CriterionKind.roe), ("10.5", .per), ("0.5", .dividendYield), ("1.5", .marketCap), ("0.855", .pbr),
                      ("-1", .per), ("열", .per), ("1.2.3", .pbr), (".", .pbr), ("１０", .roe)])
    func invalidInput(text: String, kind: CriterionKind) {
        guard case .invalid = CriterionInput.parse(text, for: kind) else { Issue.record("\(text)이 통과함"); return }
    }
    @Test func integerMessage() { #expect(CriterionInput.parse("10.5", for: .roe) == .invalid("정수로 입력하세요")) }
    @Test func codableKeepsDecimals() throws {
        let c = ScreenCriteria(limits: [.pbr: Decimal(string: "0.85")!, .roe: 10])
        #expect(try JSONDecoder().decode(ScreenCriteria.self, from: JSONEncoder().encode(c)) == c)
    }
}
