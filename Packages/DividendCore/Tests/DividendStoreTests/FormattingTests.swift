import DividendCore
import Foundation
import Testing

@Test(arguments: [
    ("2026-12-26T15:05:59Z", "배당강아지-2612270005"), // 한국 시각 12월 27일 0시 5분
    ("2027-01-02T04:09:00Z", "배당강아지-2701021309"),
]) func backupFileName(time: String, expected: String) throws {
    #expect(BackupFile.fileName(at: try Date(time, strategy: .iso8601)) == expected)
}

@Test(arguments: ["005930", "0001A0"]) func naverPageAddress(code: String) {
    #expect(listing(code).naverURL.absoluteString == "https://m.stock.naver.com/domestic/stock/\(code)")
}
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
        for (text, expected) in [
            ("", ""), ("999", "999"), ("1000", "1,000"), ("1,0000", "10,000"), ("1,00", "100"), ("1234567", "1,234,567"),
            ("1234.", "1,234."), ("1234.5678", "1,234.5678"), ("만원", "만원"), ("1.2.3", "1.2.3"), (".5", ".5"),
        ] { #expect(NumberInput.grouped(text) == expected) }
        #expect(CriterionInput.parse("10,000", for: .marketCap) == .value(10_000))
        // 비율의 쉼표는 소수점을 잘못 누른 것일 수 있다.
        #expect(CriterionInput.parse("1,5", for: .roe) != .value(15))
        for text in ["0", "1.5", ""] { #expect(NumberInput.quantity(text) == nil) }
    }
    @Test func dates() { #expect(Formatting.day(day("20270427")) == "2027. 4. 27.") }
}
