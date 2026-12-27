import Foundation
import Testing
@testable import DividendCore

@Suite struct DARTTests {
    static let key = String(repeating: "k", count: 40)
    /// 고유번호 두 개만 든, 압축하지 않은 ZIP.
    static let corporations: Data = {
        let xml = Data("""
        <?xml version="1.0" encoding="UTF-8"?><result>
        <list><corp_code>00111111</corp_code><corp_name>비상장</corp_name><stock_code> </stock_code></list>
        <list><corp_code>00222222</corp_code><corp_name>광주신세계</corp_name><stock_code>037710</stock_code></list></result>
        """.utf8)
        func number(_ value: Int, _ bytes: Int) -> Data { Data((0..<bytes).map { UInt8(value >> (8 * $0) & 0xFF) }) }
        var local = number(0x0403_4b50, 4)
        local += Data(count: 22) + number(1, 2) + number(0, 2)
        local += Data("a".utf8) + xml
        var directory = number(0x0201_4b50, 4)
        directory += Data(count: 16) + number(xml.count, 4) + number(xml.count, 4)
        directory += number(1, 2) + Data(count: 12) + number(0, 4) + Data("a".utf8)
        var end = number(0x0605_4b50, 4)
        end += Data(count: 8) + number(directory.count, 4) + number(local.count, 4) + number(0, 2)
        return local + directory + end
    }()

    static func row(_ sheet: String, _ id: String, _ values: [String: String]) -> [String: String] {
        ["sj_div": sheet, "account_id": "ifrs-full_" + id, "account_nm": id, "currency": "KRW"].merging(values) { $1 }
    }

    static func reply(_ rows: [[String: String]]) throws -> StubTransport.Reply {
        if rows.isEmpty { return (200, Data(#"{"status":"013","message":"없음"}"#.utf8)) }
        return (200, try JSONSerialization.data(withJSONObject: ["status": "000", "list": rows] as [String: Any]))
    }

    /// `reports`의 키는 "연도-보고서-재무제표"다.
    func client(_ reports: [String: [[String: String]]], hasKey: Bool = true) throws -> (DARTClient, StubTransport) {
        let transport = StubTransport { request, _ in
            if request.url!.path.hasSuffix("corpCode.xml") { return (200, Self.corporations) }
            let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
            let query = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value!) })
            #expect(query["crtfc_key"] == Self.key && query["corp_code"] == "00222222")
            return try Self.reply(reports["\(query["bsns_year"]!)-\(query["reprt_code"]!)-\(query["fs_div"]!)"] ?? [])
        }
        let vault = DARTKeyVault(store: InMemorySecretStore())
        if hasKey { try vault.save(Self.key) }
        return (DARTClient(vault: vault, transport: transport, limiter: RateLimiter(perSecond: 1000, maxConcurrent: 4)), transport)
    }

    let today = DayDate(parsing: "20261227")!

    @Test func periodsFollowFilingDates() {
        func months(_ day: String) -> [String] { DARTPeriod.candidates(asOf: DayDate(parsing: day)!).map(\.month) }
        #expect(months("20261227") == ["202609", "202606", "202603"])
        #expect(months("20261020") == ["202606", "202603", "202512"])
        #expect(months("20270201") == ["202612", "202609", "202606"])
        func expected(_ day: String) -> String { DARTPeriod.expected(asOf: DayDate(parsing: day)!).month }
        #expect(expected("20261110") == "202606")
        #expect(expected("20261127") == "202609")
        #expect(expected("20270320") == "202609")
        #expect(expected("20270410") == "202612")
    }

    @Test func trailingYearUsesOwnersShare() async throws {
        let owners = "ProfitLossAttributableToOwnersOfParent", ownersEquity = "EquityAttributableToOwnersOfParent"
        let (client, _) = try client([
            "2026-11014-CFS": [
                Self.row("IS", "ProfitLoss", ["thstrm_add_amount": "900", "frmtrm_add_amount": "800"]),
                Self.row("IS", owners, ["thstrm_amount": "10", "thstrm_add_amount": "90", "frmtrm_add_amount": "70"]),
                Self.row("SCE", ownersEquity, ["thstrm_amount": "5"]),
                Self.row("BS", ownersEquity, ["thstrm_amount": "1,100"]),
                Self.row("BS", "NoncontrollingInterests", ["thstrm_amount": "300"]),
            ],
            "2025-11011-CFS": [Self.row("CIS", owners, ["thstrm_amount": "100"])],
            "2025-11014-CFS": [Self.row("BS", ownersEquity, ["thstrm_amount": "900"])],
        ])
        let value = try #require(try await client.financials(code: "037710", asOf: today))
        #expect(value == Financials(netIncome: 120, equity: 1100, previousEquity: 900, month: "202609"))
        #expect(value.roe == 12)
        let perShare = try #require(value.perShare(price: 10, totalMarketCap: 600))
        #expect(perShare.eps == 2)
    }

    /// 소액주주 몫이 있는데 지배주주 몫을 못 찾으면 틀린 값을 내지 않는다.
    @Test func ambiguousOwnershipGivesNothing() async throws {
        let sheet = [
            Self.row("IS", "ProfitLoss", ["thstrm_amount": "100", "thstrm_add_amount": "90", "frmtrm_add_amount": "70"]),
            Self.row("BS", "Equity", ["thstrm_amount": "1000"]),
        ]
        let minority = Self.row("BS", "NoncontrollingInterests", ["thstrm_amount": "300"])
        func value(_ kind: String, _ rows: [[String: String]]) async throws -> Financials? {
            let reports = ["2026-11014-\(kind)": rows, "2025-11011-\(kind)": rows, "2025-11014-\(kind)": rows]
            return try await client(reports).0.financials(code: "037710", asOf: today)
        }
        #expect(try await value("CFS", sheet + [minority]) == nil)
        #expect(try await value("CFS", sheet)?.netIncome == 120)
        #expect(try await value("OFS", sheet)?.netIncome == 120)
        let dollars = sheet.map { $0.merging(["currency": "USD"]) { $1 } }
        #expect(try await value("OFS", dollars) == nil)
    }

    @Test func annualReportNeedsOneRequest() async throws {
        let (client, transport) = try client(["2026-11011-CFS": [
            Self.row("IS", "ProfitLoss", ["thstrm_amount": "-50"]),
            Self.row("BS", "Equity", ["thstrm_amount": "400", "frmtrm_amount": "600"]),
        ]])
        let value = try await client.financials(code: "037710", asOf: DayDate(parsing: "20270401")!)
        #expect(value == Financials(netIncome: -50, equity: 400, previousEquity: 600, month: "202612"))
        #expect(transport.requests.count == 2)
        // 고유번호 표는 다시 받지 않고, 표에 없는 종목은 묻지 않는다.
        #expect(try await client.financials(code: "999999", asOf: today) == nil)
        #expect(transport.requests.count == 2)
    }

    @Test func errorsNeverContainTheKey() async throws {
        await #expect(throws: DARTError.missingKey) {
            try await client([:], hasKey: false).0.financials(code: "037710", asOf: today)
        }
        func failing(_ reply: @escaping @Sendable (URLRequest) throws -> StubTransport.Reply) -> DARTClient {
            DARTClient(vault: DARTKeyVault(store: InMemorySecretStore()), transport: StubTransport { request, _ in try reply(request) },
                       limiter: RateLimiter(perSecond: 1000, maxConcurrent: 1))
        }
        let expected: [(String, DARTError)] = [("010", .invalidKey), ("020", .rateLimited), ("800", .unavailable), ("100", .api(code: "100"))]
        for (status, error) in expected {
            let body = Data("{\"status\":\"\(status)\",\"message\":\"\"}".utf8)
            await #expect(throws: error) { try await failing { _ in (200, body) }.verify(key: Self.key) }
        }
        do {
            try await failing { throw URLError(.timedOut, userInfo: [NSURLErrorFailingURLErrorKey: $0.url!]) }.verify(key: Self.key)
            Issue.record("오류가 나야 한다")
        } catch {
            #expect(!"\(error) \((error as NSError).userInfo)".contains(Self.key))
            #expect((error as? URLError)?.code == .timedOut)
        }
        #expect(DARTKeyVault.normalized(" \(Self.key)\n") == Self.key)
        #expect(DARTKeyVault.normalized("abc") == nil)
    }
}
