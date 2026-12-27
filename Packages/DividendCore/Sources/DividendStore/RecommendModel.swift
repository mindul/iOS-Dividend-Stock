import DividendCore
import Foundation
import Observation

public enum RecommendSort: String, CaseIterable, Sendable {
    case dividendYield, roe, per, pbr, marketCap

    var kind: CriterionKind { CriterionKind(rawValue: rawValue)! }
    public var title: String {
        switch self {
        case .dividendYield: "수익률 높은 순"
        case .roe: "ROE 높은 순"
        case .per: "PER 낮은 순"
        case .pbr: "PBR 낮은 순"
        case .marketCap: "시가총액 큰 순"
        }
    }
}

@MainActor @Observable
public final class RecommendModel {
    /// 빈 문자열은 "상관없음"이다.
    public var texts: [CriterionKind: String] = [:]
    public private(set) var errors: [CriterionKind: String] = [:]
    public var sort: RecommendSort = .dividendYield
    public private(set) var output: ScreenOutput?
    public private(set) var progress: SyncProgress?
    public private(set) var isSearching = false
    public private(set) var updatedAt: Date?
    /// 가격이 들어 있는 종목 목록을 받은 시각.
    public private(set) var listingsAt: Date?
    /// 새로 받아야 할 종목 수.
    public private(set) var outdatedCount = 0
    public var message: String?
    public var needsDownloadConsent = false

    @ObservationIgnored private var hasLoaded = false
    @ObservationIgnored private let store: MarketStore
    @ObservationIgnored private let sync: ScreenerSync
    @ObservationIgnored private let now: @Sendable () -> Date

    public init(store: MarketStore, sync: ScreenerSync, now: @escaping @Sendable () -> Date = { Date() }) {
        self.store = store
        self.sync = sync
        self.now = now
    }

    public var rows: [ScreenRow] { sorted(output?.matches ?? []) }
    public var unavailableRows: [ScreenRow] { sorted(output?.unavailable ?? []) }

    /// 지난번에 쓴 조건을 한 번만 불러온다. 입력 중인 조건을 덮어쓰지 않는다.
    public func load() async {
        guard !hasLoaded else { return }
        hasLoaded = true
        await readCriteria()
    }

    /// 백업을 가져와 저장된 조건이 바뀌었을 때 부른다.
    public func criteriaReplaced() async {
        hasLoaded = true
        errors = [:]
        output = nil
        await readCriteria()
    }

    private func readCriteria() async {
        guard let limits = try? await store.criteria().limits else { return }
        texts = limits.mapValues { "\($0)" }
    }

    /// 처음 받을 때만 동의를 구한다. 받은 데이터가 있으면 오래됐어도 먼저 조회한다.
    public func search(allowsDownload: Bool = false, force: Bool = false) async {
        guard !isSearching, let criteria = parse() else { return }
        isSearching = true
        defer { isSearching = false }
        message = nil
        do {
            try await store.saveCriteria(criteria)
            if allowsDownload {
                needsDownloadConsent = false
                await download(force: force)
            } else if try await sync.status() == .firstDownload {
                needsDownloadConsent = true
                return
            } else if let error = try await sync.refreshListings() {
                message = ErrorText.describe(error)
            }
            switch try await sync.status() {
            case .firstDownload: return
            case .outdated(let count): outdatedCount = count
            case .current: outdatedCount = 0
            }
            // 메인 스레드에서 바로 부르면 ModelActor가 메인에서 실행되어 화면이 멈춘다.
            let store = store, today = DayDate.today(now: now())
            output = try await Task.detached { try await store.screen(criteria, asOf: today) }.value
            updatedAt = try await store.oldestDividendsDate()
            listingsAt = try await store.listingsDate()
        } catch {
            message = ErrorText.describe(error)
        }
    }

    public func reset() async {
        texts = [:]
        errors = [:]
        output = nil
        message = nil
        do { try await store.saveCriteria(ScreenCriteria()) } catch { message = ErrorText.describe(error) }
    }

    private func parse() -> ScreenCriteria? {
        errors = [:]
        var criteria = ScreenCriteria()
        for kind in CriterionKind.allCases {
            switch CriterionInput.parse(texts[kind, default: ""], for: kind) {
            case .any: break
            case .value(let value): criteria.limits[kind] = value
            case .invalid(let reason): errors[kind] = reason
            }
        }
        return errors.isEmpty ? criteria : nil
    }

    private func download(force: Bool) async {
        progress = SyncProgress(phase: .listings, completed: 0, total: 0)
        defer { progress = nil }
        do {
            let report = try await sync.run(force: force) { [weak self] value in
                Task { @MainActor in if self?.progress != nil { self?.progress = value } }
            }
            if let error = report.financialsError {
                message = "실적을 받다가 멈췄습니다. \(ErrorText.describe(error))"
            } else if !report.failedCodes.isEmpty {
                message = "\(report.failedCodes.count)개 종목은 받지 못했습니다. 이어서 받기를 누르면 그 종목만 다시 받습니다."
            } else if let error = report.listingError {
                message = ErrorText.describe(error)
            }
        } catch is CancellationError {
            message = "중단했습니다. 다음에 남은 종목부터 이어서 받습니다."
        } catch {
            message = ErrorText.describe(error)
        }
    }

    private func sorted(_ rows: [ScreenRow]) -> [ScreenRow] {
        let kind = sort.kind, ascending = sort == .per || sort == .pbr
        func value(_ row: ScreenRow) -> Decimal? {
            if case .value(let value) = row.metrics.values[kind] { value } else { nil }
        }
        return rows.sorted { lhs, rhs in
            switch (value(lhs), value(rhs)) {
            case (let left?, let right?) where left != right: ascending ? left < right : left > right
            case (_?, nil): true
            case (nil, _?): false
            default: lhs.id < rhs.id
            }
        }
    }
}
