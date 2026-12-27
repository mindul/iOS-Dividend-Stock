import Foundation

public enum MasterFileError: Error, Equatable { case unexpectedFormat, tooFewListings }

/// 한국투자증권 종목 파일(cp949, 바이트 고정폭)을 읽는다.
/// 한 줄이라도 형식이 다르면 전체를 거부해 잘못된 값이 저장되지 않게 한다.
public enum MasterFileParser {
    private struct Layout {
        let tail: Int
        let price, suspended, faceValue, settlement, preferred, roe, fiscal, marketCap: Range<Int>

        static func of(_ market: Market) -> Layout {
            switch market {
            case .kospi:
                Layout(tail: 227, price: 41..<50, suspended: 60..<61, faceValue: 93..<105, settlement: 149..<151, preferred: 158..<159, roe: 195..<204, fiscal: 204..<212, marketCap: 212..<221)
            case .kosdaq:
                Layout(tail: 221, price: 36..<45, suspended: 55..<56, faceValue: 88..<100, settlement: 144..<146, preferred: 153..<154, roe: 189..<198, fiscal: 198..<206, marketCap: 206..<215)
            }
        }
    }

    private static let korean = String.Encoding(
        rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosKorean.rawValue)))

    public static func parse(_ data: Data, market: Market) throws -> [StockListing] {
        let layout = Layout.of(market)
        let lines = [UInt8](data).split(separator: 0x0A).map { $0.last == 0x0D ? $0.dropLast() : $0 }
        guard !lines.isEmpty else { throw MasterFileError.unexpectedFormat }
        return try lines.map { try listing(Array($0), layout: layout, market: market) }
    }

    private static func listing(_ line: [UInt8], layout: Layout, market: Market) throws -> StockListing {
        let tailStart = line.count - layout.tail
        // 코드 9 + ISIN 12 + 이름 40바이트
        guard tailStart == 61 else { throw MasterFileError.unexpectedFormat }
        func text(_ range: Range<Int>) throws -> String {
            guard let value = String(data: Data(line[range]), encoding: korean) else { throw MasterFileError.unexpectedFormat }
            return value.trimmingCharacters(in: .whitespaces)
        }
        /// 긴 이름은 40바이트에서 잘려 마지막 글자가 반만 남을 수 있다.
        func nameText() throws -> String {
            do { return try text(21..<tailStart) } catch { return try text(21..<tailStart - 1) }
        }
        func field(_ range: Range<Int>) throws -> String {
            try text(range.lowerBound + tailStart..<range.upperBound + tailStart)
        }
        func digits(_ range: Range<Int>) throws -> Decimal {
            let value = try field(range)
            guard !value.isEmpty, value.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Decimal(string: value) else {
                throw MasterFileError.unexpectedFormat
            }
            return number
        }
        func flag(_ range: Range<Int>) throws -> Bool {
            switch try field(range) {
            case "Y": true
            case "N": false
            default: throw MasterFileError.unexpectedFormat
            }
        }
        let code = try text(0..<9), name = try nameText()
        let group = try field(0..<2)
        guard !code.isEmpty, !name.isEmpty, group.wholeMatch(of: /[A-Z]{2}/) != nil else {
            throw MasterFileError.unexpectedFormat
        }
        let isPreferred = !["", "0"].contains(try field(layout.preferred))
        let roeText = try field(layout.roe)
        guard let roe = roeText.isEmpty ? 0 : Decimal(string: roeText, locale: Locale(identifier: "en_US_POSIX")) else {
            throw MasterFileError.unexpectedFormat
        }
        let fiscal = try field(layout.fiscal)
        return StockListing(
            code: code, name: name, market: market, group: group,
            isPreferred: isPreferred, isSuspended: try flag(layout.suspended),
            commonCode: isPreferred ? code.dropLast() + "0" : nil,
            basePrice: try digits(layout.price), roe: roe == 0 ? nil : roe,
            fiscalMonth: fiscal.count >= 6 ? String(fiscal.prefix(6)) : nil,
            settlementMonth: Int(try field(layout.settlement)).flatMap { (1...12).contains($0) ? $0 : nil },
            faceValue: FaceValue.valid(Decimal(string: try field(layout.faceValue))), marketCap: try digits(layout.marketCap))
    }
}
