import Foundation

/// 한국투자증권의 시세와 배당 일정을 조회한다. 조회 기능만 있다.
public struct KISClient: QuoteProvider, DividendProvider {
    private let vault: CredentialVault
    private let tokens: KISTokenProvider
    private let transport: any HTTPTransport
    private let limiter: RateLimiter
    private let sleeper: any Sleeper
    private let now: @Sendable () -> Date

    public init(
        vault: CredentialVault, tokens: KISTokenProvider, transport: any HTTPTransport, limiter: RateLimiter,
        sleeper: any Sleeper = TaskSleeper(), now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.vault = vault
        self.tokens = tokens
        self.transport = transport
        self.limiter = limiter
        self.sleeper = sleeper
        self.now = now
    }

    public func quote(code: String) async throws -> Quote {
        struct Reply: Decodable {
            struct Output: Decodable { let stck_prpr: String; let eps, bps, hts_avls: String? }
            let output: Output
        }
        let data = try await get(
            "uapi/domestic-stock/v1/quotations/inquire-price", id: "FHKST01010100",
            query: ["FID_COND_MRKT_DIV_CODE": "J", "FID_INPUT_ISCD": code])
        guard let output = try? JSONDecoder().decode(Reply.self, from: data).output, let price = Self.decimal(output.stck_prpr) else {
            throw KISError.malformedResponse
        }
        let perShare = PerShare(eps: output.eps.flatMap(Self.decimal) ?? 0, bps: output.bps.flatMap(Self.decimal) ?? 0)
        let marketCap = output.hts_avls.flatMap(Self.decimal).flatMap { $0 > 0 ? $0 : nil }
        return Quote(code: code, price: price, perShare: perShare, marketCap: marketCap, fetchedAt: now())
    }

    public func dividends(code: String, from: DayDate, to: DayDate) async throws -> [DividendRecord] {
        struct Reply: Decodable {
            struct Row: Decodable { let record_date, divi_kind, per_sto_divi_amt, divi_pay_dt: String; let face_val, divi_rate: String? }
            let output1: [Row]?
        }
        let data = try await get(
            "uapi/domestic-stock/v1/ksdinfo/dividend", id: "HHKDB669102C0",
            query: ["CTS": "", "GB1": "0", "F_DT": from.compact, "T_DT": to.compact, "SHT_CD": code, "HIGH_GB": ""])
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { throw KISError.malformedResponse }
        return try (reply.output1 ?? []).map { row in
            guard let recordDate = DayDate(parsing: row.record_date), let amount = Self.decimal(row.per_sto_divi_amt) else {
                throw KISError.malformedResponse
            }
            let faceValue = FaceValue.valid(row.face_val.flatMap(Self.decimal)) ?? FaceValue.derived(amount: amount, rate: row.divi_rate.flatMap(Self.decimal))
            return DividendRecord(
                code: code, recordDate: recordDate, kind: DividendKind(kisName: row.divi_kind),
                amount: amount, payDate: DayDate(parsing: row.divi_pay_dt), faceValue: faceValue)
        }
    }

    private static func decimal(_ text: String) -> Decimal? {
        Decimal(string: text.trimmingCharacters(in: .whitespaces), locale: Locale(identifier: "en_US_POSIX"))
    }

    private struct Status: Decodable { let rt_cd, msg_cd, msg1: String? }

    private func get(_ path: String, id: String, query: [String: String]) async throws -> Data {
        guard let credentials = try vault.load() else { throw KISError.missingCredentials }
        let url = KISEndpoint.base.appending(path: path)
            .appending(queryItems: query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) })
        var rateRetries = 0
        var renewedToken = false
        while true {
            let token = try await tokens.token()
            var request = URLRequest(url: url)
            request.allHTTPHeaderFields = [
                "authorization": "Bearer \(token)", "appkey": credentials.appKey, "appsecret": credentials.appSecret,
                "tr_id": id, "custtype": "P", "content-type": "application/json; charset=utf-8",
            ]
            let (data, _) = try await limiter.run { [request] in try await transport.send(request) }
            guard let status = try? JSONDecoder().decode(Status.self, from: data) else { throw KISError.malformedResponse }
            if status.rt_cd == "0" { return data }
            switch status.msg_cd {
            case "EGW00201" where rateRetries < 3:
                rateRetries += 1
                try await sleeper.sleep(seconds: 1)
            case "EGW00201":
                throw KISError.rateLimited
            case "EGW00121" where !renewedToken, "EGW00123" where !renewedToken:
                renewedToken = true
                await tokens.invalidate(token)
            default:
                throw KISError.api(
                    code: status.msg_cd ?? "", message: redact(status.msg1 ?? "", credentials: credentials, token: token))
            }
        }
    }
}
