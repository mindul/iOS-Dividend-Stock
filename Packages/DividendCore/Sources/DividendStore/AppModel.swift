import DividendCore
import Foundation
import Observation

public struct WatchRow: Identifiable, Sendable {
    public var id: String { entry.code }
    public let entry: WatchEntry
    public let row: ScreenRow
    public let result: ScreenResult
    public let isListed: Bool
    /// 현재가를 받은 시각. 아직 받지 못했으면 nil.
    public let quoteDate: Date?
    public var hasQuote: Bool { quoteDate != nil }

    public var reachedTarget: Bool {
        guard hasQuote, isListed, let target = entry.targetPrice else { return false }
        return row.price <= target
    }
}

/// 백업을 가져오기 직전에 보관한 기록.
public struct PreviousRecords: Codable, Equatable, Sendable {
    public let savedAt: Date
    public let data: Data
}

/// 배당·보유·관심 화면이 함께 쓰는 상태.
@MainActor @Observable
public final class AppModel {
    public private(set) var holdings: [HoldingRow] = []
    public private(set) var soldOut: [StockListing] = []
    public private(set) var dashboard: DividendDashboard?
    public private(set) var watch: [WatchRow] = []
    public private(set) var criteria = ScreenCriteria()
    public private(set) var isRefreshing = false
    public private(set) var isLoaded = false
    public private(set) var failedCodes: Set<String> = []
    public private(set) var hasCredentials = false
    public var message: String?
    public private(set) var previousRecords: PreviousRecords? {
        didSet { defaults.set(previousRecords.flatMap { try? JSONEncoder().encode($0) }, forKey: "previousRecords") }
    }

    /// 배당소득세율(%).
    public var taxPercent: Decimal { didSet { defaults.set("\(taxPercent)", forKey: "taxPercent") } }
    public var notificationsEnabled: Bool { didSet { defaults.set(notificationsEnabled, forKey: "notificationsEnabled") } }

    /// 갱신 중에 들어온 요청. 값은 강제 갱신 여부다.
    @ObservationIgnored private var queuedRefresh: Bool?
    @ObservationIgnored public let store: MarketStore
    @ObservationIgnored public let sync: ScreenerSync
    @ObservationIgnored let vault: CredentialVault
    @ObservationIgnored private let refresher: RefreshService
    @ObservationIgnored private let tokens: KISTokenProvider
    @ObservationIgnored private let calendar: TradingCalendar
    @ObservationIgnored private let fundamentals: (any FundamentalsProvider)?
    /// 같은 날 같은 종목을 다시 받지 않는다.
    @ObservationIgnored private var fundamentalsCache: [String: (day: DayDate, value: Fundamentals)] = [:]
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: @Sendable () -> Date

    public init(
        store: MarketStore, refresher: RefreshService, sync: ScreenerSync, vault: CredentialVault, tokens: KISTokenProvider,
        calendar: TradingCalendar, fundamentals: (any FundamentalsProvider)? = nil, defaults: UserDefaults = .standard, now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.store = store
        self.refresher = refresher
        self.sync = sync
        self.vault = vault
        self.tokens = tokens
        self.calendar = calendar
        self.fundamentals = fundamentals
        self.defaults = defaults
        self.now = now
        taxPercent = defaults.string(forKey: "taxPercent").flatMap { Decimal(string: $0) } ?? Decimal(string: "15.4")!
        notificationsEnabled = defaults.bool(forKey: "notificationsEnabled")
        hasCredentials = (try? vault.load()) != nil
        previousRecords = defaults.data(forKey: "previousRecords").flatMap { try? JSONDecoder().decode(PreviousRecords.self, from: $0) }
    }

    public var watchCodes: Set<String> { Set(watch.map(\.id)) }
    public var today: DayDate { .today(now: now()) }
    public var taxRate: Decimal { taxPercent / 100 }

    public var plannedNotifications: [PlannedNotification] {
        notificationsEnabled ? NotificationPlanner.plan(dashboard?.notificationEvents ?? [], now: now()) : []
    }

    /// 저장된 데이터로 화면을 다시 계산한다.
    public func reload() async {
        do {
            let today = today
            holdings = try await store.holdingRows(asOf: today)
            soldOut = try await store.soldOutListings()
            dashboard = try await store.dashboard(asOf: today, taxRate: taxRate, calendar: calendar)
            criteria = try await store.criteria()
            let entries = Dictionary(uniqueKeysWithValues: try await store.watchEntries().map { ($0.code, $0) })
            var rows: [WatchRow] = []
            for row in try await store.watchRows(asOf: today) {
                guard let entry = entries[row.id] else { continue }
                rows.append(WatchRow(
                    entry: entry, row: row, result: criteria.evaluate(row.metrics),
                    isListed: try await store.isListed(code: row.id), quoteDate: try await store.quote(code: row.id)?.fetchedAt))
            }
            watch = rows.enumerated()
                .sorted { ($1.element.result.passCount, $0.offset) < ($0.element.result.passCount, $1.offset) }
                .map(\.element)
        } catch {
            message = ErrorText.describe(error)
        }
        isLoaded = true
    }

    /// 저장된 값을 먼저 보여준 뒤 보유·관심종목을 갱신한다.
    public func refresh(force: Bool) async {
        guard !isRefreshing else {
            // 갱신 중에 추가한 종목도 놓치지 않도록 끝난 뒤 한 번 더 돈다.
            queuedRefresh = force || queuedRefresh == true
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        await reload()
        var next: Bool? = force
        while let force = next {
            queuedRefresh = nil
            let report = await refresher.refresh(force: force)
            failedCodes = report.failedCodes
            message = report.message
            await reload()
            next = queuedRefresh
        }
    }

    public func stockDetail(code: String) async -> StockDetail? { try? await store.stockDetail(code: code, asOf: today) }

    /// 종목 상세 화면을 열 때 그 종목의 현재가를 받는다.
    public func refreshDetail(code: String) async throws {
        try await refresher.refreshQuote(code: code)
        if try await store.trackedCodes().contains(code) { await reload() }
    }

    /// ROE, PER, PBR 중 빈 값이 있을 때만 네이버 증권에서 받는다. 받지 못하면 nil.
    public func missingFundamentals(for row: ScreenRow) async -> Fundamentals? {
        guard row.metrics.lacksFundamentals, let fundamentals else { return nil }
        let code = row.listing.commonCode ?? row.id, day = today
        if let cached = fundamentalsCache[code], cached.day == day { return cached.value }
        guard let value = try? await fundamentals.fundamentals(code: code) else { return nil }
        fundamentalsCache[code] = (day, value)
        return value
    }

    public func prepareSearch() async throws { try await refresher.refreshListings() }

    // MARK: 기록

    public func saveTrade(_ entry: TradeEntry) async throws {
        try await store.saveTrade(entry)
        await reload()
    }

    public func deleteTrade(id: UUID) async throws {
        try await store.deleteTrade(id: id)
        await reload()
    }

    public func deleteHoldings(codes: Set<String>) async throws {
        try await store.deleteTrades(codes: codes)
        await reload()
    }

    public func saveWatch(_ entry: WatchEntry) async throws {
        try await store.saveWatch(entry)
        await reload()
    }

    public func toggleWatch(code: String) async throws {
        if try await store.watchEntries().contains(where: { $0.code == code }) {
            try await store.deleteWatch(code: code)
        } else {
            try await store.saveWatch(WatchEntry(code: code, createdAt: now()))
        }
        await reload()
    }

    public func deleteWatch(codes: Set<String>) async throws {
        try await store.deleteWatch(codes: codes)
        await reload()
    }

    public func setOverride(_ record: DividendRecord, amount: Decimal?, payDate: DayDate?) async throws {
        try await store.setOverride(code: record.code, recordDate: record.recordDate, kind: record.kind, amount: amount, payDate: payDate)
        await reload()
    }

    public func exportBackup() async throws -> Data { try await store.exportBackup(taxRate: taxRate).encoded() }

    public func importBackup(_ data: Data) async throws {
        let backup = try BackupFile.decode(data)
        try backup.validate()
        // 도중에 앱이 꺼져도 되돌릴 수 있도록 바꾸기 전에 보관한다.
        let older = previousRecords, current = try await store.exportBackup(taxRate: taxRate)
        if !(current.trades.isEmpty && current.watchItems.isEmpty && current.overrides.isEmpty) {
            previousRecords = PreviousRecords(savedAt: now(), data: try current.encoded())
        }
        do { try await store.importBackup(backup) } catch {
            previousRecords = older
            throw error
        }
        taxPercent = backup.taxRate * 100
        await reload()
    }

    // MARK: API 키

    /// 토큰을 실제로 발급해 보고, 실패하면 이전 키로 되돌린다.
    public func saveCredentials(appKey: String, appSecret: String) async throws {
        guard let credentials = KISCredentials(appKey: appKey, appSecret: appSecret) else { throw KISError.missingCredentials }
        let previous = try vault.load()
        try vault.save(credentials)
        do {
            _ = try await tokens.token()
            hasCredentials = true
            message = nil
        } catch {
            if let previous { try vault.save(previous) } else { try vault.clear() }
            hasCredentials = previous != nil
            throw error
        }
    }

    public func clearCredentials() throws {
        try vault.clear()
        hasCredentials = false
    }
}
