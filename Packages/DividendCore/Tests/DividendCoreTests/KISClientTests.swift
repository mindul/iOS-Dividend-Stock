import Foundation
import Testing
@testable import DividendCore

@Suite struct KISClientTests {
    let from = DayDate(parsing: "20231226")!, to = DayDate(parsing: "20271226")!

    @Test func quoteParsing() async throws {
        let h = try KISHarness { r, _ in r.isTokenRequest ? KISHarness.token() : KISHarness.quote }
        let q = try await h.client.quote(code: "033780")
        #expect(q.price == 159500 && q.perShare == PerShare(eps: 8973, bps: 89409) && q.fetchedAt == KISHarness.now)
        let r = try #require(h.transport.requests.last)
        #expect(r.url!.path == "/uapi/domestic-stock/v1/quotations/inquire-price")
        #expect(r.value(forHTTPHeaderField: "tr_id") == "FHKST01010100")
        #expect(r.value(forHTTPHeaderField: "authorization") == "Bearer TOKEN")
        #expect(r.httpMethod == "GET")
    }
    @Test func dividendParsing() async throws {
        let body = #"{"rt_cd":"0","msg_cd":"","msg1":"정상처리 되었습니다.","output1":[{"record_date":"20260821","sht_cd":"033780","divi_kind":"분기","per_sto_divi_amt":"2000","divi_rate":"40.00","divi_pay_dt":"2026/09/07","high_divi_gb":"Y"},{"record_date":"20261231","sht_cd":"033780","divi_kind":"결산","per_sto_divi_amt":"0","divi_rate":"0.00","divi_pay_dt":"","high_divi_gb":""}]}"#
        let h = try KISHarness { r, _ in r.isTokenRequest ? KISHarness.token() : (200, Data(body.utf8)) }
        let d = try await h.client.dividends(code: "033780", from: from, to: to)
        // 액면가가 없으면 배당률 40%로 5,000원을 되짚는다.
        #expect(d.map(\.faceValue) == [5000, nil])
        #expect(d.map { $0.adjusted(to: nil).amount } == [2000, 0])
        #expect(d.map { DividendRecord(code: $0.code, recordDate: $0.recordDate, kind: $0.kind, amount: $0.amount, payDate: $0.payDate) } == [Samples.record("033780", "20260821", "분기", 2000, "20260907"), Samples.record("033780", "20261231", "결산", 0, "")])
        let query = try #require(URLComponents(url: h.transport.requests.last!.url!, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(Dictionary(uniqueKeysWithValues: query.map { ($0.name, $0.value ?? "") })
            == ["CTS": "", "GB1": "0", "F_DT": "20231226", "T_DT": "20271226", "SHT_CD": "033780", "HIGH_GB": ""])
    }
    @Test func faceValueParsing() async throws {
        let body = #"{"rt_cd":"0","output1":[{"record_date":"20260630","divi_kind":"분기","face_val":"500","per_sto_divi_amt":"75","divi_rate":"15.00","divi_pay_dt":""},{"record_date":"20260331","divi_kind":"분기","face_val":"0","per_sto_divi_amt":"75","divi_rate":"0.00","divi_pay_dt":""}]}"#
        let h = try KISHarness { r, _ in r.isTokenRequest ? KISHarness.token() : (200, Data(body.utf8)) }
        #expect(try await h.client.dividends(code: "1", from: from, to: to).map(\.faceValue) == [500, nil])
    }
    @Test func missingDividendsAreEmpty() async throws {
        let h = try KISHarness { r, _ in r.isTokenRequest ? KISHarness.token() : (200, Data(#"{"rt_cd":"0","msg1":"없음"}"#.utf8)) }
        #expect(try await h.client.dividends(code: "1", from: from, to: to).isEmpty)
    }
    @Test func requestRateRetry() async throws {
        let h = try KISHarness { r, i in r.isTokenRequest ? KISHarness.token() : i < 3 ? KISHarness.failure("EGW00201") : KISHarness.quote }
        #expect(try await h.client.quote(code: "033780").price == 159500)
        #expect(h.sleeper.sleeps == [1, 1])
    }
    @Test func requestRateGivesUpAfterFourTries() async throws {
        let h = try KISHarness { r, _ in r.isTokenRequest ? KISHarness.token() : KISHarness.failure("EGW00201") }
        await #expect(throws: KISError.rateLimited) { try await h.client.quote(code: "033780") }
        #expect(h.transport.requests.filter { !$0.isTokenRequest }.count == 4)
    }
    @Test func expiredTokenRetriesOnce() async throws {
        let h = try KISHarness { r, i in r.isTokenRequest ? KISHarness.token("T\(i)") : i == 1 ? KISHarness.failure("EGW00123") : KISHarness.quote }
        _ = try await h.client.quote(code: "033780")
        #expect(h.transport.requests.last?.value(forHTTPHeaderField: "authorization") == "Bearer T2")
    }
    @Test func errorsNeverContainSecrets() async throws {
        let h = try KISHarness { r, _ in r.isTokenRequest ? KISHarness.token() : KISHarness.failure("X1", "KEY123 SECRET456 TOKEN 거부") }
        let error = await #expect(throws: KISError.self) { try await h.client.quote(code: "033780") }
        let text = String(describing: error)
        for secret in ["KEY123", "SECRET456", "TOKEN"] { #expect(!text.contains(secret)) }
        #expect(text.contains("거부"))
    }
    @Test func htmlResponseIsMalformed() async throws {
        let h = try KISHarness { r, _ in r.isTokenRequest ? KISHarness.token() : (404, Data("<html>".utf8)) }
        await #expect(throws: KISError.malformedResponse) { try await h.client.quote(code: "033780") }
    }

    @Test(arguments: [(#""hts_avls":"45232","#, Decimal(45232)), (#""hts_avls":"0","#, nil), ("", nil)] as [(String, Decimal?)])
    func quoteReadsMarketCap(field: String, expected: Decimal?) async throws {
        let reply = Data("{\"rt_cd\":\"0\",\"output\":{\(field)\"stck_prpr\":\"24250\",\"eps\":\"3688.00\",\"bps\":\"31745.00\"}}".utf8)
        let h = try KISHarness { r, _ in r.isTokenRequest ? KISHarness.token() : (200, reply) }
        #expect(try await h.client.quote(code: "175330").marketCap == expected)
    }
}
