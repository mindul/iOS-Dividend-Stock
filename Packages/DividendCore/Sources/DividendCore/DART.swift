import Foundation

public enum DARTError: Error, Equatable { case missingKey, invalidKey, rateLimited, unavailable, malformedResponse, api(code: String) }

/// 최근 1년 실적. 자회사 소액주주 몫을 뺀 지배주주 기준이고 단위는 원이다.
public struct Financials: Equatable, Sendable {
    public let netIncome, equity: Decimal
    /// 1년 전 자본. ROE의 평균 자본을 구할 때 쓴다.
    public let previousEquity: Decimal?
    /// 실적 기준년월. 예: 202609
    public let month: String

    public init(netIncome: Decimal, equity: Decimal, previousEquity: Decimal?, month: String) {
        self.netIncome = netIncome
        self.equity = equity
        self.previousEquity = previousEquity
        self.month = month
    }

    public var roe: Decimal? {
        guard let previousEquity, equity + previousEquity > 0 else { return nil }
        return netIncome / ((equity + previousEquity) / 2) * 100
    }

    /// `totalMarketCap`은 우선주까지 더한 시가총액(원)이고, `price`는 그때의 보통주 가격이다.
    public func perShare(price: Decimal, totalMarketCap: Decimal) -> PerShare? {
        guard price > 0, totalMarketCap > 0 else { return nil }
        return PerShare(eps: netIncome * price / totalMarketCap, bps: equity * price / totalMarketCap)
    }
}

public protocol FinancialsProvider: Sendable {
    /// 인증키가 있어 조회할 수 있는지 여부.
    var isReady: Bool { get }
    /// 자료가 없거나 지배주주 몫을 구분할 수 없으면 nil. 12월 결산 법인만 다룬다.
    func financials(code: String, asOf: DayDate) async throws -> Financials?
}

/// 12월 결산 법인의 정기보고서.
public struct DARTPeriod: Equatable, Sendable {
    public let year, quarter: Int

    var reportCode: String { ["11013", "11012", "11014", "11011"][quarter - 1] }
    public var month: String { String(format: "%04d%02d", year, quarter * 3) }

    private var previous: DARTPeriod { quarter == 1 ? DARTPeriod(year: year - 1, quarter: 4) : DARTPeriod(year: year, quarter: quarter - 1) }
    /// 기간이 끝난 다음 날.
    private var nextDay: DayDate { quarter == 4 ? DayDate(year: year + 1, month: 1, day: 1)! : DayDate(year: year, month: quarter * 3 + 1, day: 1)! }

    /// 이미 나왔을 수 있는 보고서를 최근 것부터 고른다.
    static func candidates(asOf today: DayDate) -> [DARTPeriod] {
        var period = DARTPeriod(year: today.year, quarter: 4), found: [DARTPeriod] = []
        while found.count < 3 {
            if period.nextDay.adding(days: 25) <= today { found.append(period) }
            period = period.previous
        }
        return found
    }

    /// 제출 기한(분기 45일, 사업보고서 90일)이 지나 모든 회사가 냈어야 하는 가장 최근 기간.
    public static func expected(asOf today: DayDate) -> DARTPeriod {
        var period = DARTPeriod(year: today.year, quarter: 4)
        while period.nextDay.adding(days: period.quarter == 4 ? 95 : 50) > today { period = period.previous }
        return period
    }
}

public struct DARTKeyVault: Sendable {
    private let store: any SecretStore
    public init(store: any SecretStore) { self.store = store }

    /// 앞뒤 공백을 뺀 40자리 키. 형식이 다르면 nil.
    public static func normalized(_ text: String) -> String? {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.wholeMatch(of: /[0-9A-Za-z]{40}/) == nil ? nil : key
    }
    public func load() throws -> String? { try store.read("dartKey") }
    public func save(_ key: String) throws { try store.write(key, for: "dartKey") }
    public func clear() throws { try store.delete("dartKey") }
}

/// 금융감독원 OpenDART에서 정기보고서의 재무제표를 조회한다.
public struct DARTClient: FinancialsProvider {
    private static let base = URL(string: "https://opendart.fss.or.kr/api")!
    private let vault: DARTKeyVault
    private let transport: any HTTPTransport
    private let limiter: RateLimiter
    private let corporations = CorporationCache()

    public init(vault: DARTKeyVault, transport: any HTTPTransport, limiter: RateLimiter) {
        self.vault = vault
        self.transport = transport
        self.limiter = limiter
    }

    public var isReady: Bool { (try? vault.load()) != nil }

    /// 삼성전자의 기업 개황을 조회해 키가 맞는지 확인한다.
    public func verify(key: String) async throws { _ = try await get("company.json", key: key, query: ["corp_code": "00126380"]) }

    public func financials(code: String, asOf: DayDate) async throws -> Financials? {
        guard let key = try vault.load() else { throw DARTError.missingKey }
        guard let corporation = try await corporations.codes({ try await corporationCodes(key: key) })[code] else { return nil }
        for period in DARTPeriod.candidates(asOf: asOf) {
            for statement in ["CFS", "OFS"] {
                func report(_ period: DARTPeriod) async throws -> [Account] {
                    try await accounts(corporation, period, statement: statement, key: key)
                }
                let latest = try await report(period)
                guard !latest.isEmpty else { continue }
                // 연결재무제표가 있는데 읽지 못했다고 별도재무제표를 쓰면 기준이 달라지므로 여기서 끝낸다.
                if period.quarter == 4 { return Self.annual(latest, period, isSeparate: statement == "OFS") }
                let annual = try await report(DARTPeriod(year: period.year - 1, quarter: 4))
                let yearAgo = try await report(DARTPeriod(year: period.year - 1, quarter: period.quarter))
                return Self.interim(latest, annual: annual, yearAgo: yearAgo, period, isSeparate: statement == "OFS")
            }
        }
        return nil
    }

    // MARK: 계산

    private static func annual(_ report: [Account], _ period: DARTPeriod, isSeparate: Bool) -> Financials? {
        let reader = Reader([report], isSeparate: isSeparate)
        guard let net = reader.values(.netIncome, [(report, { $0.thstrm_amount })]),
              let equity = reader.values(.equity, [(report, { $0.thstrm_amount })]) else { return nil }
        let previous = reader.values(.equity, [(report, { $0.thstrm_amount }), (report, { $0.frmtrm_amount })])
        return Financials(netIncome: net[0], equity: previous?[0] ?? equity[0], previousEquity: previous?[1], month: period.month)
    }

    /// 최근 1년 순이익 = 작년 연간 + 올해 누적 - 작년 같은 기간 누적
    private static func interim(_ report: [Account], annual: [Account], yearAgo: [Account], _ period: DARTPeriod, isSeparate: Bool) -> Financials? {
        let reader = Reader([report, annual, yearAgo], isSeparate: isSeparate), isFirst = period.quarter == 1
        guard let net = reader.values(.netIncome, [
            (annual, { $0.thstrm_amount }),
            (report, { $0.thstrm_add_amount.nonEmpty ?? (isFirst ? $0.thstrm_amount : nil) }),
            (report, { $0.frmtrm_add_amount.nonEmpty ?? (isFirst ? $0.frmtrm_q_amount : nil) }),
        ]), let equity = reader.values(.equity, [(report, { $0.thstrm_amount })]) else { return nil }
        let both = reader.values(.equity, [(report, { $0.thstrm_amount }), (yearAgo, { $0.thstrm_amount })])
        return Financials(netIncome: net[0] + net[1] - net[2], equity: both?[0] ?? equity[0], previousEquity: both?[1], month: period.month)
    }

    private struct Reader {
        enum Kind { case netIncome, equity }
        /// 지배주주 몫이 없을 때 전체 금액을 써도 되는지 여부. 소액주주 몫이 있으면 값이 틀어지므로 쓰지 않는다.
        private let allowsTotal: Bool

        init(_ reports: [[Account]], isSeparate: Bool) {
            allowsTotal = isSeparate || !reports.joined().contains {
                ["ifrs-full_ProfitLossAttributableToNoncontrollingInterests", "ifrs-full_NoncontrollingInterests"].contains($0.account_id)
                    || $0.account_nm.contains("비지배")
            }
        }

        /// 모든 금액을 같은 계정에서 읽을 수 있을 때만 돌려준다.
        func values(_ kind: Kind, _ sources: [([Account], (Account) -> String?)]) -> [Decimal]? {
            let owner = kind == .equity ? "ifrs-full_EquityAttributableToOwnersOfParent" : "ifrs-full_ProfitLossAttributableToOwnersOfParent"
            let total = kind == .equity ? "ifrs-full_Equity" : "ifrs-full_ProfitLoss"
            let statements: Set<String> = kind == .equity ? ["BS"] : ["IS", "CIS"]
            for account in allowsTotal ? [owner, total] : [owner] {
                let found = sources.compactMap { report, field in
                    report.lazy.filter { statements.contains($0.sj_div) && $0.account_id == account && ($0.currency ?? "KRW") == "KRW" }
                        .compactMap { DARTClient.amount(field($0)) }.first
                }
                if found.count == sources.count { return found }
            }
            return nil
        }
    }

    fileprivate static func amount(_ text: String?) -> Decimal? {
        let cleaned = (text ?? "").replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces)
        guard cleaned.wholeMatch(of: /-?[0-9]{1,20}/) != nil else { return nil }
        return Decimal(string: cleaned)
    }

    // MARK: 요청

    struct Account: Decodable, Sendable {
        let sj_div, account_id, account_nm: String
        let currency, thstrm_amount, thstrm_add_amount, frmtrm_amount, frmtrm_q_amount, frmtrm_add_amount: String?
    }

    private func accounts(_ corporation: String, _ period: DARTPeriod, statement: String, key: String) async throws -> [Account] {
        struct Reply: Decodable { let list: [Account]? }
        let data = try await get("fnlttSinglAcntAll.json", key: key, query: [
            "corp_code": corporation, "bsns_year": "\(period.year)", "reprt_code": period.reportCode, "fs_div": statement])
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw DARTError.malformedResponse }
        return reply.list ?? []
    }

    private func corporationCodes(key: String) async throws -> [String: String] {
        let data = try await send("corpCode.xml", key: key, query: [:])
        guard data.starts(with: Data("PK".utf8)) else {
            // 오류일 때는 ZIP 대신 XML이 온다.
            let text = String(decoding: data, as: UTF8.self)
            throw Self.error(text.firstMatch(of: /<status>([0-9]+)<\/status>/).map { String($0.1) } ?? "")
        }
        let codes = CorporationParser.parse(try ZipReader.firstEntry(data))
        guard !codes.isEmpty else { throw DARTError.malformedResponse }
        return codes
    }

    private func get(_ path: String, key: String, query: [String: String]) async throws -> Data {
        struct Status: Decodable { let status: String }
        let data = try await send(path, key: key, query: query)
        guard let status = try? JSONDecoder().decode(Status.self, from: data).status else { throw DARTError.malformedResponse }
        // 013은 조회된 자료가 없다는 뜻이다.
        guard status == "000" || status == "013" else { throw Self.error(status) }
        return data
    }

    private func send(_ path: String, key: String, query: [String: String]) async throws -> Data {
        let items = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        let request = URLRequest(url: Self.base.appending(path: path).appending(queryItems: [URLQueryItem(name: "crtfc_key", value: key)] + items))
        do {
            let (data, response) = try await limiter.run { try await transport.send(request) }
            guard response.statusCode == 200 else { throw URLError(.badServerResponse) }
            return data
        } catch let error as URLError {
            // 원래 오류에는 키가 든 주소가 남아 있으므로 종류만 넘긴다.
            throw URLError(error.code)
        }
    }

    private static func error(_ status: String) -> DARTError {
        switch status {
        case "010", "011", "012", "901": .invalidKey
        case "020": .rateLimited
        case "800": .unavailable
        default: .api(code: status)
        }
    }
}

private extension Optional<String> {
    var nonEmpty: String? { flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } }
}

/// 종목코드로 DART 고유번호를 찾는 표. 여러 종목을 동시에 조회해도 한 번만 받는다.
private actor CorporationCache {
    private var task: Task<[String: String], any Error>?

    func codes(_ load: @escaping @Sendable () async throws -> [String: String]) async throws -> [String: String] {
        let current = task ?? Task { try await load() }
        task = current
        do { return try await current.value } catch {
            if task == current { task = nil }
            throw error
        }
    }
}

private final class CorporationParser: NSObject, XMLParserDelegate {
    private var codes: [String: String] = [:]
    private var text = "", corporation = "", stock = ""

    static func parse(_ data: Data) -> [String: String] {
        let delegate = CorporationParser(), parser = XMLParser(data: data)
        parser.delegate = delegate
        return parser.parse() ? delegate.codes : [:]
    }

    func parser(_: XMLParser, didStartElement name: String, namespaceURI _: String?, qualifiedName _: String?, attributes _: [String: String]) {
        text = ""
        if name == "list" { corporation = ""; stock = "" }
    }
    func parser(_: XMLParser, foundCharacters string: String) { text += string }
    func parser(_: XMLParser, didEndElement name: String, namespaceURI _: String?, qualifiedName _: String?) {
        switch name {
        case "corp_code": corporation = text.trimmingCharacters(in: .whitespacesAndNewlines)
        case "stock_code": stock = text.trimmingCharacters(in: .whitespacesAndNewlines)
        case "list": if !stock.isEmpty, !corporation.isEmpty { codes[stock] = corporation }
        default: break
        }
    }
}
