import Testing
@testable import DividendCore

@Suite struct DividendAnalyzerTests {
    let d = Samples.asOf

    @Test func kisKindNames() {
        #expect(DividendKind(kisName: "결산") == .settlement)
        #expect(DividendKind(kisName: "분기") == .interim)
        #expect(DividendKind(kisName: "반기") == .interim)
    }
    @Test func statusSeparatesZeroFromMissingPayDate() {
        #expect(Samples.ktng[0].status == .undetermined)
        #expect(Samples.ktng[1].status == .confirmed)
        #expect(Samples.macquarie[0].status == .payDatePending)
    }
    @Test func ktngTrailingIgnoresUndetermined() {
        #expect(DividendAnalyzer.trailing(Samples.ktng, asOf: d) == TrailingDividend(reported: 6600, normalized: 6600, hasOutlier: false))
    }
    @Test func samsungSpecialDividendIsNormalized() { // 4601 > 2 × 중앙값 371
        #expect(DividendAnalyzer.trailing(Samples.samsungPref, asOf: d) == TrailingDividend(reported: 5914, normalized: 1684, hasOutlier: true))
    }
    @Test func futurePendingDividendIsNotTrailing() {
        #expect(DividendAnalyzer.trailing(Samples.macquarie, asOf: d).reported == 730)
    }
    @Test func januaryKeepsLastYearsSettlement() {
        #expect(DividendAnalyzer.trailing(Samples.samsungPref, asOf: DayDate(parsing: "20270115")!).reported == 5914)
    }
    @Test func shortHistoryIsNotAnOutlier() {
        let r = [Samples.record("1", "20260630", "분기", 1000, "20260801"), Samples.record("1", "20260331", "분기", 100, "20260501")]
        #expect(!DividendAnalyzer.trailing(r, asOf: d).hasOutlier)
    }
}
