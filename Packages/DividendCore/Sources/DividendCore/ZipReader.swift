import Compression
import Foundation

public enum ZipError: Error { case invalidArchive, unsupportedMethod }

/// 종목 파일처럼 항목이 하나인 ZIP에서 첫 항목만 푼다.
public enum ZipReader {
    private static let maximumSize = 64 * 1024 * 1024

    public static func firstEntry(_ data: Data) throws -> Data {
        let bytes = [UInt8](data)
        func number(_ offset: Int, _ length: Int) throws -> Int {
            guard offset >= 0, offset + length <= bytes.count else { throw ZipError.invalidArchive }
            return (0..<length).reduce(0) { $0 | Int(bytes[offset + $1]) << (8 * $1) }
        }
        guard bytes.count >= 22,
              let end = stride(from: bytes.count - 22, through: max(0, bytes.count - 65_557), by: -1)
                  .first(where: { (try? number($0, 4)) == 0x0605_4b50 })
        else { throw ZipError.invalidArchive }

        let directory = try number(end + 16, 4)
        guard try number(directory, 4) == 0x0201_4b50 else { throw ZipError.invalidArchive }
        let method = try number(directory + 10, 2)
        let compressedSize = try number(directory + 20, 4)
        let size = try number(directory + 24, 4)
        let local = try number(directory + 42, 4)
        guard try number(local, 4) == 0x0403_4b50, size <= maximumSize else { throw ZipError.invalidArchive }
        let start = local + 30 + (try number(local + 26, 2)) + (try number(local + 28, 2))
        guard start + compressedSize <= bytes.count else { throw ZipError.invalidArchive }
        let content = bytes[start..<start + compressedSize]

        switch method {
        case 0:
            return Data(content)
        case 8:
            guard size > 0 else { return Data() }
            var output = [UInt8](repeating: 0, count: size)
            let written = content.withContiguousStorageIfAvailable {
                compression_decode_buffer(&output, size, $0.baseAddress!, $0.count, nil, COMPRESSION_ZLIB)
            }
            guard written == size else { throw ZipError.invalidArchive }
            return Data(output)
        default:
            throw ZipError.unsupportedMethod
        }
    }
}
