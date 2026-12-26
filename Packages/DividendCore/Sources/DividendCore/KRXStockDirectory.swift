import Foundation

public struct KRXStockDirectory: StockDirectory {
    private let transport: any HTTPTransport
    private let minimumCount: Int

    public init(transport: any HTTPTransport, minimumCount: Int = 1000) {
        self.transport = transport
        self.minimumCount = minimumCount
    }

    public func listings() async throws -> [StockListing] {
        async let kospi = load(.kospi)
        async let kosdaq = load(.kosdaq)
        let all = try await kospi + kosdaq
        guard all.count >= minimumCount else { throw MasterFileError.tooFewListings }
        return all
    }

    private func load(_ market: Market) async throws -> [StockListing] {
        let url = URL(string: "https://new.real.download.dws.co.kr/common/master/\(market.rawValue)_code.mst.zip")!
        let (data, response) = try await transport.send(URLRequest(url: url))
        guard response.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try MasterFileParser.parse(ZipReader.firstEntry(data), market: market)
    }
}
