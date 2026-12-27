import Foundation
import Testing
@testable import DividendCore

@Suite struct MasterFileParserTests {
    func listings(_ market: Market) throws -> [String: StockListing] {
        let data = try ZipReader.firstEntry(fixture("\(market.rawValue)_sample.mst.zip"))
        return Dictionary(uniqueKeysWithValues: try MasterFileParser.parse(data, market: market).map { ($0.code, $0) })
    }
    @Test func ktng() throws {
        let s = try #require(try listings(.kospi)["033780"])
        #expect(s.name == "KT&G" && s.roe == Decimal(string: "12.13") && s.fiscalMonth == "202609")
        #expect(s.basePrice == 162600 && s.settlementMonth == 12 && s.marketCap == 168795)
        #expect(!s.isPreferred && s.commonCode == nil && s.isScreenable)
        #expect(s.faceValue == 5000)
    }
    @Test func preferredSharesPointToCommon() throws {
        let all = try listings(.kospi)
        let samsung = try #require(all["005935"])
        #expect(samsung.name == "삼성전자우")
        #expect(samsung.isPreferred && samsung.commonCode == "005930" && samsung.roe == nil)
        #expect(all["03473K"]?.commonCode == "034730")
    }
    @Test func infraFundIsScreenableWithoutROE() throws {
        let s = try #require(try listings(.kospi)["088980"])
        #expect(s.group == "IF" && s.isScreenable && s.roe == nil && s.fiscalMonth == nil && s.faceValue == nil)
    }
    @Test func etfIsNotScreenable() throws {
        #expect(try #require(try listings(.kospi).values.first { $0.group == "EF" }).isScreenable == false)
    }
    @Test func negativeROE() throws {
        #expect(try listings(.kospi).values.contains { ($0.roe ?? 0) < 0 })
    }
    @Test func kosdaqUsesItsOwnLayout() throws {
        let s = try #require(try listings(.kosdaq)["035900"])
        #expect(s.name == "JYP Ent." && s.roe == 17 && s.marketCap == 16735 && s.settlementMonth == 12 && s.basePrice == 47100 && s.faceValue == 500)
    }
    @Test func nameCutInsideACharacterIsKept() throws {
        let data = try ZipReader.firstEntry(fixture("kospi_sample.mst.zip"))
        var line = Array(try #require([UInt8](data).split(separator: 0x0A).first))
        // 이름 40바이트를 "가" 19자 + 공백 + 잘린 글자의 앞 바이트로 채운다.
        line.replaceSubrange(21..<61, with: Array(repeating: [0xB0, 0xA1] as [UInt8], count: 19).flatMap { $0 } + [0x20, 0xB0])
        let parsed = try MasterFileParser.parse(Data(line), market: .kospi)
        #expect(parsed.first?.name == String(repeating: "가", count: 19))
    }
    @Test func wrongLayoutIsRejected() throws {
        let data = try ZipReader.firstEntry(fixture("kospi_sample.mst.zip"))
        #expect(throws: (any Error).self) { try MasterFileParser.parse(data, market: .kosdaq) }
        #expect(throws: (any Error).self) { try MasterFileParser.parse(data.dropLast(40), market: .kospi) }
        #expect(throws: (any Error).self) { try MasterFileParser.parse(Data(), market: .kospi) }
    }
    @Test func truncatedZipIsRejected() throws {
        let zip = try fixture("kospi_sample.mst.zip")
        #expect(throws: (any Error).self) { try ZipReader.firstEntry(zip.prefix(zip.count / 2)) }
        #expect(throws: (any Error).self) { try ZipReader.firstEntry(Data("<html>".utf8)) }
    }
}
