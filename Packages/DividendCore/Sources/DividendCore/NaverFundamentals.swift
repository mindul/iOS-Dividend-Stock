import Foundation

/// 증권사 자료에 없는 값을 채울 때 쓰는 실적. 없는 항목은 nil.
public struct Fundamentals: Equatable, Sendable {
    public let roe, eps, bps: Decimal?
    /// 실적 기준년월. 예: 202609
    public let roeMonth, perShareMonth: String?

    public init(roe: Decimal?, roeMonth: String?, eps: Decimal?, bps: Decimal?, perShareMonth: String?) {
        self.roe = roe
        self.roeMonth = roeMonth
        self.eps = eps
        self.bps = bps
        self.perShareMonth = perShareMonth
    }
}

public protocol FundamentalsProvider: Sendable {
    func fundamentals(code: String) async throws -> Fundamentals
}

/// 네이버증권 모바일 페이지가 쓰는 주소를 읽는다. 공식 API가 아니므로 언제든 막히거나 형식이 바뀔 수 있다.
/// 한 종목의 상세 화면을 열 때만 쓰고, 여러 종목을 한꺼번에 받는 데 쓰지 않는다.
public struct NaverFundamentalsClient: FundamentalsProvider {
    private let transport: any HTTPTransport

    public init(transport: any HTTPTransport) { self.transport = transport }

    public func fundamentals(code: String) async throws -> Fundamentals {
        async let summary = Self.result { try await perShare(code) }
        async let quarters = Self.result { try await roe(code) }
        // 한쪽만 받아도 받은 값은 쓴다.
        switch (await summary, await quarters) {
        case (.failure(let error), .failure): throw error
        case (let summary, let quarters):
            let perShare = try? summary.get(), roe = try? quarters.get()
            return Fundamentals(roe: roe?.value, roeMonth: roe?.month, eps: perShare?.eps, bps: perShare?.bps, perShareMonth: perShare?.month)
        }
    }

    private static func result<T: Sendable>(_ work: @Sendable () async throws -> T) async -> Result<T, any Error> {
        do { return .success(try await work()) } catch { return .failure(error) }
    }

    private func perShare(_ code: String) async throws -> (eps: Decimal?, bps: Decimal?, month: String?) {
        struct Reply: Decodable {
            struct Info: Decodable { let code: String; let value, valueDesc: String? }
            let totalInfos: [Info]
        }
        let infos = try await get(Reply.self, "\(code)/integration").totalInfos
        let eps = infos.first { $0.code == "eps" }, bps = infos.first { $0.code == "bps" }
        return (Self.number(eps?.value), Self.number(bps?.value), Self.month(eps?.valueDesc) ?? Self.month(bps?.valueDesc))
    }

    /// 추정치를 뺀 가장 최근 분기의 ROE.
    private func roe(_ code: String) async throws -> (value: Decimal, month: String)? {
        struct Reply: Decodable {
            struct Info: Decodable { let trTitleList: [Period]; let rowList: [Row] }
            struct Period: Decodable { let isConsensus, key: String }
            struct Row: Decodable { let title: String; let columns: [String: Cell] }
            struct Cell: Decodable { let value: String? }
            let financeInfo: Info?
        }
        guard let info = try await get(Reply.self, "\(code)/finance/quarter").financeInfo,
              let row = info.rowList.first(where: { $0.title == "ROE" }) else { return nil }
        for period in info.trTitleList.filter({ $0.isConsensus == "N" }).sorted(by: { $0.key > $1.key }) {
            if let value = Self.number(row.columns[period.key]?.value) { return (value, period.key) }
        }
        return nil
    }

    private func get<T: Decodable>(_ type: T.Type, _ path: String) async throws -> T {
        let url = URL(string: "https://m.stock.naver.com/api/stock")!.appending(path: path)
        let (data, response) = try await transport.send(URLRequest(url: url))
        guard response.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(type, from: data)
    }

    /// "6,488원", "-1.25", "N/A"를 읽는다. 0은 값이 없는 것으로 본다.
    private static func number(_ text: String?) -> Decimal? {
        guard let text else { return nil }
        let cleaned = text.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "원", with: "").trimmingCharacters(in: .whitespaces)
        guard cleaned.wholeMatch(of: /-?[0-9]{1,13}(\.[0-9]{1,4})?/) != nil,
              let value = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX")), value != 0 else { return nil }
        return value
    }

    /// "2026.09." → "202609"
    private static func month(_ text: String?) -> String? {
        let digits = (text ?? "").filter(\.isNumber)
        return digits.count == 6 ? digits : nil
    }
}
