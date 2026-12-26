import DividendCore
import Foundation
import Testing
@testable import DividendStore

@Suite struct BackupImportTests {
    func filled() async throws -> MarketStore {
        let s = try makeStore()
        try await s.saveTrade(trade(.buy, "20260105", 10))
        try await s.saveWatch(WatchEntry(code: "000001", memo: "메모", targetPrice: 5000, createdAt: now))
        try await s.apply(dividends: ktngDividends, for: "033780", fetchedAt: now)
        try await s.setOverride(code: "033780", recordDate: day("20260821"), kind: .interim, amount: 2100, payDate: day("20260908"))
        try await s.saveCriteria(ScreenCriteria(limits: [.pbr: Decimal(string: "0.85")!]))
        return s
    }
    @Test func roundTripIntoAnEmptyStore() async throws {
        let backup = try await filled().exportBackup(taxRate: Decimal(string: "0.154")!)
        let decoded = try BackupFile.decode(backup.encoded())
        #expect(decoded == backup)
        let other = try makeStore()
        try await other.saveTrade(trade(.buy, "20250105", 1, code: "999999"))
        try await other.importBackup(decoded)
        #expect(try await other.exportBackup(taxRate: Decimal(string: "0.154")!) == backup)
    }
    @Test func reimportingTheSameFileIsStable() async throws {
        let s = try await filled(), backup = try await s.exportBackup(taxRate: 0)
        try await s.importBackup(backup)
        #expect(try await s.exportBackup(taxRate: 0) == backup)
        #expect(try await s.dividendRecords(code: "033780").count == 3)
    }
    @Test func invalidBackupsChangeNothing() async throws {
        let s = try await filled(), before = try await s.exportBackup(taxRate: 0)
        let oversold = BackupFile(version: 1, trades: [trade(.sell, "20260105", 1)], watchItems: [], overrides: [], criteria: .init(), taxRate: 0)
        await #expect(throws: PositionError.self) { try await s.importBackup(oversold) }
        let future = BackupFile(version: 2, trades: [], watchItems: [], overrides: [], criteria: .init(), taxRate: 0)
        await #expect(throws: BackupError.unsupportedVersion) { try await s.importBackup(future) }
        let once = trade(.buy, "20260105", 1)
        let duplicated = BackupFile(version: 1, trades: [once, once], watchItems: [], overrides: [], criteria: .init(), taxRate: 0)
        await #expect(throws: BackupError.invalidContent) { try await s.importBackup(duplicated) }
        #expect(try await s.exportBackup(taxRate: 0) == before)
    }
    @Test func backupHasNoSecrets() async throws {
        let text = String(decoding: try await filled().exportBackup(taxRate: 0).encoded(), as: UTF8.self).lowercased()
        for word in ["appkey", "appsecret", "token"] { #expect(!text.contains(word)) }
    }
}
