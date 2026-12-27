#if DEBUG
import DividendCore
import DividendStore
import Foundation

/// 키 없이 화면을 확인하기 위한 예시 데이터. 2026-12-26에 조회한 실제 값이며 배포 빌드에는 들어가지 않는다.
enum DemoData {
    @MainActor static func services() throws -> AppServices {
        let secrets = Secrets(), vault = CredentialVault(store: secrets), provider = Provider()
        if !ProcessInfo.processInfo.arguments.contains("-nokey") {
            try vault.save(KISCredentials(appKey: "demo", appSecret: "demo")!)
        }
        let dartVault = DARTKeyVault(store: secrets)
        try dartVault.save(String(repeating: "0", count: 40))
        let suite = "demo"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return try AppServices.assemble(
            store: MarketStore(modelContainer: try MarketStore.makeContainer(inMemory: true)), directory: provider, quotes: provider,
            dividends: provider, financials: provider,
            dart: DARTClient(vault: dartVault, transport: Refusing(), limiter: RateLimiter(perSecond: 8, maxConcurrent: 1)), dartVault: dartVault, vault: vault, tokens: KISTokenProvider(vault: vault, store: secrets, transport: Refusing()), defaults: defaults)
    }

    private struct Refusing: HTTPTransport {
        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            (Data(#"{"error_code":"EGW00103"}"#.utf8), HTTPURLResponse(url: request.url!, statusCode: 403, httpVersion: nil, headerFields: nil)!)
        }
    }

    private final class Secrets: SecretStore, @unchecked Sendable {
        private let lock = NSLock()
        private var values: [String: String] = [:]
        func read(_ key: String) throws -> String? { lock.withLock { values[key] } }
        func write(_ value: String, for key: String) throws { lock.withLock { values[key] = value } }
        func delete(_ key: String) throws { lock.withLock { values[key] = nil } }
    }

    private struct Provider: StockDirectory, QuoteProvider, DividendProvider, FinancialsProvider {
        struct Item {
            let name: String, price: Decimal, eps: Decimal, bps: Decimal, roe: Decimal?, cap: Decimal
            var group = "ST", common: String?
            let dividends: [(String, String, Decimal, String)]
        }
        static let items: [String: Item] = [
            "033780": Item(name: "KT&G", price: 159_500, eps: 8973, bps: 89_409, roe: Decimal(string: "12.13"), cap: 168_795, dividends: [
                ("20261231", "결산", 0, ""), ("20260821", "분기", 2000, "20260907"), ("20260227", "결산", 4600, "20260427"),
                ("20250822", "분기", 1400, "20250908"), ("20250228", "결산", 4200, "20250428")]),
            "024110": Item(name: "기업은행", price: 18_860, eps: 3400, bps: 45_716, roe: Decimal(string: "7.28"), cap: 149_198, dividends: [
                ("20261231", "결산", 0, ""), ("20260731", "분기", 210, "20260828"), ("20260331", "결산", 1048, "20260423"),
                ("20250331", "결산", 1065, "20250424")]),
            "088980": Item(name: "맥쿼리인프라", price: 9690, eps: 0, bps: 0, roe: nil, cap: 46_647, group: "IF", dividends: [
                ("20261231", "결산", 350, ""), ("20260630", "분기", 350, "20260828"), ("20251231", "결산", 380, "20260227"),
                ("20250630", "반기", 380, "20250829")]),
            // 증권사 자료에 실적이 없는 종목. 배당 기준일은 예시다.
            "037710": Item(name: "광주신세계", price: 35_800, eps: 0, bps: 0, roe: nil, cap: 2719, dividends: [
                ("20260930", "분기", 600, ""), ("20260630", "분기", 600, ""), ("20260331", "분기", 600, ""), ("20251231", "결산", 2400, "")]),
            "005930": Item(name: "삼성전자", price: 183_900, eps: 6564, bps: 63_997, roe: Decimal(string: "42.26"), cap: 10_570_071, dividends: []),
            "005935": Item(name: "삼성전자우", price: 157_300, eps: 0, bps: 0, roe: nil, cap: 1_242_070, common: "005930", dividends: [
                ("20261231", "결산", 0, ""), ("20260930", "분기", 4601, "20261127"), ("20260630", "분기", 374, "20260828"),
                ("20260331", "분기", 372, "20260529"), ("20251231", "결산", 567, "20260417"), ("20250930", "분기", 370, "20251119"),
                ("20250630", "분기", 367, "20250820"), ("20250331", "분기", 365, "20250520")]),
        ]
        /// KT&G가 5,000원에서 1,000원으로 액면분할한 것처럼 보여준다.
        static var isSplit: Bool { ProcessInfo.processInfo.arguments.contains("-split") }
        func listings() async throws -> [StockListing] {
            Self.items.map { code, item in
                StockListing(
                    code: code, name: item.name, market: .kospi, group: item.group, isPreferred: item.common != nil, isSuspended: false,
                    commonCode: item.common, basePrice: item.price, roe: item.roe, fiscalMonth: item.roe == nil ? nil : "202609", settlementMonth: 12,
                    faceValue: Self.isSplit && code == "033780" ? 1000 : nil, marketCap: item.cap)
            }
        }
        func quote(code: String) async throws -> Quote {
            guard let item = Self.items[code] else { throw KISError.malformedResponse }
            return Quote(code: code, price: item.price, perShare: PerShare(eps: item.eps, bps: item.bps), fetchedAt: Date())
        }
        var isReady: Bool { true }
        /// 네이버 증권의 값에 맞춰 만든 예시.
        func financials(code: String, asOf: DayDate) async throws -> Financials? {
            guard code == "037710" else { return nil }
            return Financials(netIncome: 50_700_000_000, equity: 877_000_000_000, previousEquity: 844_600_000_000, month: "202609")
        }
        func dividends(code: String, from: DayDate, to: DayDate) async throws -> [DividendRecord] {
            (Self.items[code]?.dividends ?? []).map {
                DividendRecord(code: code, recordDate: DayDate(parsing: $0.0)!, kind: DividendKind(kisName: $0.1), amount: $0.2, payDate: DayDate(parsing: $0.3),
                    faceValue: Self.isSplit ? 5000 : nil)
            }
        }
    }
}
#endif
