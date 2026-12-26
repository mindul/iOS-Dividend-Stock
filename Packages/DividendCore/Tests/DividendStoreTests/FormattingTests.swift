import DividendCore
import Foundation
import Testing
@testable import DividendStore

@Suite struct FormattingTests {
    @Test func money() {
        #expect(Formatting.won(3_240_000) == "3,240,000원")
        #expect(Formatting.signedWon(-500) == "▼ 500원")
        #expect(Formatting.signedWon(500) == "▲ 500원")
        #expect(Formatting.signedWon(0) == "0원")
    }
    @Test func ratiosAreRoundedDown() {
        #expect(Formatting.percent(Decimal(string: "4.138")!) == "4.1%")
        #expect(Formatting.percent(Decimal(string: "9.99")!) == "9.9%")
        #expect(Formatting.metric(.value(Decimal(string: "0.857")!), kind: .pbr) == "0.85")
        #expect(Formatting.metric(.value(168_795), kind: .marketCap) == "168,795억")
        #expect(Formatting.metric(.negative, kind: .per) == "적자")
        #expect(Formatting.metric(.unavailable, kind: .per) == "–")
    }
    @Test func numberInput() {
        #expect(NumberInput.decimal(" 159,500 ") == 159_500)
        #expect(NumberInput.decimal("15.4") == Decimal(string: "15.4"))
        for text in ["", "-1", "1.2.3", "만원", "."] { #expect(NumberInput.decimal(text) == nil) }
        #expect(NumberInput.quantity("1,200") == 1200)
        for text in ["0", "1.5", ""] { #expect(NumberInput.quantity(text) == nil) }
    }
    @Test func dates() { #expect(Formatting.day(day("20270427")) == "2027. 4. 27.") }
}
