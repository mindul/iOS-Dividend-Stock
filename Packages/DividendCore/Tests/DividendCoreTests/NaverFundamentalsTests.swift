import Foundation
import Testing
@testable import DividendCore

struct NaverFundamentalsTests {
    /// 2026-12-27에 받은 광주신세계 응답에서 쓰는 부분만 남긴 것.
    private static let summary = #"{"totalInfos":[{"code":"lastClosePrice","key":"전일","value":"35,800"},{"code":"eps","key":"EPS","value":"6,488원","valueDesc":"2026.09."},{"code":"bps","key":"BPS","value":"114,485원","valueDesc":"2026.09."}]}"#
    private static let quarters = #"{"financeInfo":{"trTitleList":[{"isConsensus":"N","title":"2026.06.","key":"202606"},{"isConsensus":"N","title":"2026.09.","key":"202609"},{"isConsensus":"Y","title":"2026.12.","key":"202612"}],"rowList":[{"title":"매출액","columns":{"202609":{"value":"441","cx":null}}},{"title":"ROE","columns":{"202606":{"value":"5.76"},"202609":{"value":"5.89"},"202612":{"value":"7.00"}}}]}}"#

    private func client(summary: String = summary, quarters: String = quarters, status: @escaping @Sendable (Bool) -> Int = { _ in 200 }) -> (NaverFundamentalsClient, StubTransport) {
        let transport = StubTransport { request, _ in
            let isSummary = request.url!.path.hasSuffix("integration")
            return (status(isSummary), Data((isSummary ? summary : quarters).utf8))
        }
        return (NaverFundamentalsClient(transport: transport), transport)
    }

    @Test func readsLatestActualResults() async throws {
        let (client, transport) = client()
        let value = try await client.fundamentals(code: "037710")
        #expect(value == Fundamentals(roe: Decimal(string: "5.89"), roeMonth: "202609", eps: 6488, bps: 114_485, perShareMonth: "202609"))
        #expect(Set(transport.requests.map { $0.url!.absoluteString }) == [
            "https://m.stock.naver.com/api/stock/037710/integration", "https://m.stock.naver.com/api/stock/037710/finance/quarter"])
    }

    @Test func missingValuesStayEmpty() async throws {
        let (client, _) = client(
            summary: #"{"totalInfos":[{"code":"eps","value":"-1,250원","valueDesc":"2026.09."},{"code":"bps","value":"N/A"}]}"#,
            quarters: #"{"financeInfo":null}"#)
        let value = try await client.fundamentals(code: "088980")
        #expect(value == Fundamentals(roe: nil, roeMonth: nil, eps: -1250, bps: nil, perShareMonth: "202609"))
    }

    @Test func keepsOneHalfWhenTheOtherFails() async throws {
        let value = try await client(status: { $0 ? 500 : 200 }).0.fundamentals(code: "037710")
        #expect(value.roe == Decimal(string: "5.89") && value.eps == nil)
        await #expect(throws: (any Error).self) { try await client(status: { _ in 403 }).0.fundamentals(code: "037710") }
        await #expect(throws: (any Error).self) { try await client(summary: "<html>", quarters: "<html>").0.fundamentals(code: "037710") }
    }

    @Test func fillsOnlyEmptyMetrics() {
        let source = Fundamentals(roe: 5, roeMonth: "202609", eps: -10, bps: 200, perShareMonth: "202609")
        let trailing = DividendAnalyzer.trailing([], asOf: DayDate(parsing: "20261227")!)
        let base = MetricsBuilder.make(price: 100, roe: 12, perShare: nil, marketCap: 1, trailing: trailing, usesCommonStock: false)
        #expect(base.lacksFundamentals)
        let (metrics, filled) = base.filling(from: source, price: 100)
        #expect(filled == [.per, .pbr])
        #expect(metrics.values[.roe] == .value(12) && metrics.values[.per] == .negative && metrics.values[.pbr] == .value(Decimal(string: "0.5")!))
        #expect(metrics.values[.dividendYield] == .unavailable)
        #expect(!metrics.lacksFundamentals)
    }
}
