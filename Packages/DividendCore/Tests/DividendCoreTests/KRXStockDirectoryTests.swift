import Foundation
import Testing
@testable import DividendCore

@Suite struct KRXStockDirectoryTests {
    func transport(failKosdaq: Bool = false) throws -> StubTransport {
        let kospi = try fixture("kospi_sample.mst.zip"), kosdaq = try fixture("kosdaq_sample.mst.zip")
        return StubTransport { request, _ in
            if request.url!.path.contains("kospi") { return (200, kospi) }
            return failKosdaq ? (503, Data()) : (200, kosdaq)
        }
    }
    @Test func combinesMarkets() async throws {
        let all = try await KRXStockDirectory(transport: transport(), minimumCount: 1).listings()
        #expect(Set(all.map(\.market)) == [.kospi, .kosdaq])
    }
    @Test func oneMarketFailingFailsAll() async throws {
        let directory = KRXStockDirectory(transport: try transport(failKosdaq: true), minimumCount: 1)
        await #expect(throws: (any Error).self) { try await directory.listings() }
    }
    @Test func tooFewListingsIsAnError() async throws {
        let directory = KRXStockDirectory(transport: try transport())
        await #expect(throws: MasterFileError.tooFewListings) { try await directory.listings() }
    }
}
