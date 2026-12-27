import DividendCore
import Foundation
import SwiftData

public struct ScreenRow: Identifiable, Sendable {
    public var id: String { listing.code }
    public let listing: StockListing
    /// 0이면 시세를 모른다.
    public let price: Decimal
    /// ROE 실적 기준년월. 우선주는 보통주의 값이다.
    public let roeFiscalMonth: String?
    /// ROE, PER, PBR에 쓴 DART 실적의 기준년월. 증권사 값을 썼으면 nil.
    public let dartMonth: String?
    public let metrics: StockMetrics
}

public struct ScreenOutput: Sendable {
    public let matches: [ScreenRow]
    /// 미충족은 아니지만 값이 없어 판정하지 못한 종목.
    public let unavailable: [ScreenRow]
}

public struct StockDetail: Sendable {
    public let row: ScreenRow
    /// 현재가를 받은 시각. 종목 목록의 가격을 쓰면 nil.
    public let quoteDate: Date?
}

@ModelActor
public actor MarketStore {
    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema([
            StockEntity.self, DividendEntity.self, QuoteEntity.self, TradeEntity.self,
            WatchItemEntity.self, CriteriaEntity.self, SyncStateEntity.self, FinancialsEntity.self,
        ])
        return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory))
    }

    // MARK: 종목

    public func apply(listings: [StockListing], at date: Date) throws {
        var existing = Dictionary(uniqueKeysWithValues: try all(StockEntity.self).map { ($0.code, $0) })
        // 파일이 일부만 왔을 때 멀쩡한 종목을 상장폐지로 처리하지 않는다.
        let previous = existing.values.count(where: \.isListed)
        if previous >= 1000, listings.count * 10 < previous * 9 { throw MasterFileError.tooFewListings }
        for listing in listings {
            if let entity = existing.removeValue(forKey: listing.code) {
                entity.update(listing)
            } else {
                modelContext.insert(StockEntity(listing))
            }
        }
        for missing in existing.values { missing.isListed = false }
        try updateSyncDate(date, for: .listings)
        try modelContext.save()
    }

    public func listingsDate() throws -> Date? { try syncDate(.listings) }

    public func listing(code: String) throws -> StockListing? { try stock(code)?.listing }

    public func isListed(code: String) throws -> Bool { try stock(code)?.isListed ?? false }

    /// 이름이 검색어로 시작하는 종목을 먼저 보여준다.
    public func search(_ text: String) throws -> [StockListing] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        return try modelContext.fetch(FetchDescriptor<StockEntity>(predicate: #Predicate { $0.isListed }))
            .filter { $0.name.localizedCaseInsensitiveContains(query) || $0.code.localizedCaseInsensitiveContains(query) }
            .sorted { lhs, rhs in
                let left = lhs.name.lowercased().hasPrefix(query.lowercased()), right = rhs.name.lowercased().hasPrefix(query.lowercased())
                return left == right ? lhs.name < rhs.name : left
            }
            .prefix(50)
            .map(\.listing)
    }

    // MARK: 배당

    public func apply(dividends: [DividendRecord], for code: String, fetchedAt: Date) throws {
        try replaceDividends(dividends, for: code, fetchedAt: fetchedAt)
        try modelContext.save()
    }

    func apply(dividendBatch: [String: [DividendRecord]], fetchedAt: Date) throws {
        for (code, records) in dividendBatch { try replaceDividends(records, for: code, fetchedAt: fetchedAt) }
        try modelContext.save()
    }

    private func replaceDividends(_ records: [DividendRecord], for code: String, fetchedAt: Date) throws {
        var existing = Dictionary(uniqueKeysWithValues: try dividendEntities(code).map { ($0.key, $0) })
        // 같은 기준일과 종류가 겹치면 금액이 있는 행을 남긴다.
        let unique = Dictionary(records.map { (DividendEntity.key(code, $0.recordDate, $0.kind), $0) }) { $0.amount >= $1.amount ? $0 : $1 }
        for (key, record) in unique {
            let entity: DividendEntity
            if let found = existing.removeValue(forKey: key) {
                entity = found
            } else {
                entity = DividendEntity(code: code, recordDate: record.recordDate, kind: record.kind)
                modelContext.insert(entity)
            }
            entity.apiAmount = record.amount
            entity.apiPayDate = record.payDate?.compact
            entity.faceValue = record.faceValue
        }
        for stale in existing.values {
            if stale.overrideAmount == nil {
                modelContext.delete(stale)
            } else {
                stale.apiAmount = nil
                stale.apiPayDate = nil
            }
        }
        try stock(code)?.dividendsFetchedAt = fetchedAt
    }

    /// `amount`가 nil이면 수정값을 지우고 API 값으로 돌아간다.
    public func setOverride(code: String, recordDate: DayDate, kind: DividendKind, amount: Decimal?, payDate: DayDate?) throws {
        let key = DividendEntity.key(code, recordDate, kind)
        let found = try modelContext.fetch(FetchDescriptor<DividendEntity>(predicate: #Predicate { $0.key == key })).first
        if let amount {
            let entity = found ?? DividendEntity(code: code, recordDate: recordDate, kind: kind)
            if found == nil { modelContext.insert(entity) }
            entity.overrideAmount = amount
            entity.overridePayDate = payDate?.compact
            // 지급일이 아직 발표되지 않았다면 나중에 발표된 값을 쓴다.
            entity.hidesPayDate = payDate == nil && entity.apiPayDate != nil
        } else if let found {
            found.overrideAmount = nil
            found.overridePayDate = nil
            found.hidesPayDate = false
            if found.apiAmount == nil { modelContext.delete(found) }
        }
        try modelContext.save()
    }

    /// 발표된 금액 그대로의 기록.
    public func dividendRecords(code: String) throws -> [DividendRecord] {
        try dividendEntities(code).compactMap(\.record).sorted { $0.recordDate > $1.recordDate }
    }

    /// 액면분할을 맞춰 계산에 쓰는 기록.
    func adjustedRecords(code: String) throws -> [DividendRecord] {
        let faceValue = try stock(code)?.faceValue
        return try dividendRecords(code: code).map { $0.adjusted(to: faceValue) }
    }

    public func overriddenKeys(code: String) throws -> Set<DividendKey> {
        Set(try dividendEntities(code).filter { $0.overrideAmount != nil }.compactMap(\.record?.key))
    }

    func dividendsDate(code: String) throws -> Date? { try stock(code)?.dividendsFetchedAt }

    // MARK: 시세

    public func apply(quote: Quote) throws {
        let code = quote.code
        if let entity = try modelContext.fetch(FetchDescriptor<QuoteEntity>(predicate: #Predicate { $0.code == code })).first {
            entity.price = quote.price
            entity.eps = quote.perShare.eps
            entity.bps = quote.perShare.bps
            entity.marketCap = quote.marketCap
            entity.fetchedAt = quote.fetchedAt
        } else {
            modelContext.insert(QuoteEntity(quote))
        }
        try modelContext.save()
    }

    public func quote(code: String) throws -> Quote? {
        try modelContext.fetch(FetchDescriptor<QuoteEntity>(predicate: #Predicate { $0.code == code })).first.map {
            Quote(code: $0.code, price: $0.price, perShare: PerShare(eps: $0.eps, bps: $0.bps), marketCap: $0.marketCap, fetchedAt: $0.fetchedAt)
        }
    }

    public func apply(perShare: PerShare, for code: String, fetchedAt: Date) throws {
        try apply(perShareBatch: [code: perShare], fetchedAt: fetchedAt)
    }

    func apply(perShareBatch: [String: PerShare], fetchedAt: Date) throws {
        for (code, value) in perShareBatch {
            guard let entity = try stock(code) else { continue }
            entity.eps = value.eps
            entity.bps = value.bps
            entity.perShareFetchedAt = fetchedAt
        }
        try modelContext.save()
    }

    // MARK: 실적

    func apply(financialsBatch: [String: Financials?], fetchedAt: Date) throws {
        for (code, value) in financialsBatch {
            let entity = try financialsEntity(code) ?? FinancialsEntity(code: code, fetchedAt: fetchedAt)
            if entity.modelContext == nil { modelContext.insert(entity) }
            // 새 보고서를 읽지 못했을 때 이전 실적을 지우지 않는다.
            if let value { entity.financials = value }
            entity.fetchedAt = fetchedAt
        }
        try modelContext.save()
    }

    private func financialsEntity(_ code: String) throws -> FinancialsEntity? {
        try modelContext.fetch(FetchDescriptor<FinancialsEntity>(predicate: #Predicate { $0.code == code })).first
    }

    /// 보통주 실적을 우선주까지 더한 시가총액에 맞춰 주당 값으로 바꾼다.
    private static func reported(_ financials: Financials?, base: StockEntity?, totalMarketCap: Decimal) -> Reported? {
        guard let financials, let base, base.settlementMonth == 12,
              let perShare = financials.perShare(price: base.basePrice, totalMarketCap: totalMarketCap * 100_000_000) else { return nil }
        return Reported(perShare: perShare, roe: financials.roe, month: financials.month)
    }

    private struct Reported { let perShare: PerShare, roe: Decimal?, month: String }

    /// 결산월이 없는 이전 버전의 종목 목록인지 여부.
    func lacksSettlementMonths() throws -> Bool {
        try modelContext.fetchCount(FetchDescriptor<StockEntity>(predicate: #Predicate { $0.settlementMonth != nil })) == 0
    }

    // MARK: 거래

    /// 같은 id가 있으면 고친다. 보유 수량이 음수가 되는 변경은 거부한다.
    public func saveTrade(_ entry: TradeEntry) throws {
        let others = try trades(code: entry.code).filter { $0.id != entry.id }
        _ = try PositionCalculator.position(others + [entry])
        let id = entry.id
        if let old = try modelContext.fetch(FetchDescriptor<TradeEntity>(predicate: #Predicate { $0.id == id })).first {
            old.update(entry)
        } else {
            modelContext.insert(TradeEntity(entry))
        }
        try modelContext.save()
    }

    public func deleteTrade(id: UUID) throws {
        guard let entity = try modelContext.fetch(FetchDescriptor<TradeEntity>(predicate: #Predicate { $0.id == id })).first else { return }
        _ = try PositionCalculator.position(try trades(code: entity.code).filter { $0.id != id })
        modelContext.delete(entity)
        try modelContext.save()
    }

    /// 종목의 거래 기록을 모두 지운다.
    public func deleteTrades(codes: Set<String>) throws {
        for entity in try all(TradeEntity.self) where codes.contains(entity.code) { modelContext.delete(entity) }
        try modelContext.save()
    }

    public func trades(code: String?) throws -> [TradeEntry] {
        let entities = if let code {
            try modelContext.fetch(FetchDescriptor<TradeEntity>(predicate: #Predicate { $0.code == code }))
        } else {
            try all(TradeEntity.self)
        }
        return entities.compactMap(\.entry).sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
    }

    // MARK: 관심종목과 조건

    public func saveWatch(_ entry: WatchEntry) throws {
        if let old = try watchItem(entry.code) {
            old.memo = entry.memo
            old.targetPrice = entry.targetPrice
        } else {
            modelContext.insert(WatchItemEntity(entry))
        }
        try modelContext.save()
    }

    public func deleteWatch(code: String) throws {
        try deleteWatch(codes: [code])
    }

    public func deleteWatch(codes: Set<String>) throws {
        for code in codes { if let old = try watchItem(code) { modelContext.delete(old) } }
        try modelContext.save()
    }

    public func watchEntries() throws -> [WatchEntry] { try all(WatchItemEntity.self).map(\.entry).sorted { $0.createdAt < $1.createdAt } }

    public func criteria() throws -> ScreenCriteria {
        ScreenCriteria(limits: Dictionary(uniqueKeysWithValues: try all(CriteriaEntity.self).compactMap { entity in
            CriterionKind(rawValue: entity.kind).map { ($0, entity.limit) }
        }))
    }

    public func saveCriteria(_ criteria: ScreenCriteria) throws {
        try replaceCriteria(criteria)
        try modelContext.save()
    }

    func replaceCriteria(_ criteria: ScreenCriteria) throws {
        var existing = Dictionary(uniqueKeysWithValues: try all(CriteriaEntity.self).map { ($0.kind, $0) })
        for (kind, limit) in criteria.limits {
            if let old = existing.removeValue(forKey: kind.rawValue) {
                old.limit = limit
            } else {
                modelContext.insert(CriteriaEntity(kind: kind, limit: limit))
            }
        }
        for removed in existing.values { modelContext.delete(removed) }
    }

    public func trackedCodes() throws -> Set<String> {
        Set(try all(TradeEntity.self).map(\.code) + all(WatchItemEntity.self).map(\.code))
    }

    // MARK: 조회

    /// 관심종목의 지표. 현재가를 쓰고, 상장폐지된 종목도 남긴다.
    public func watchRows(asOf: DayDate) throws -> [ScreenRow] {
        try watchEntries().map { try currentRow(code: $0.code, quote: quote(code: $0.code), asOf: asOf) }
    }

    /// 종목 상세 화면의 지표. 종목 목록보다 오래된 시세는 쓰지 않는다.
    public func stockDetail(code: String, asOf: DayDate) throws -> StockDetail? {
        guard try stock(code) != nil else { return nil }
        var quote = try quote(code: code)
        if let fetchedAt = quote?.fetchedAt, let listed = try listingsDate(), listed.timeIntervalSince(fetchedAt) > 86_400 { quote = nil }
        return StockDetail(row: try currentRow(code: code, quote: quote, asOf: asOf), quoteDate: quote?.fetchedAt)
    }

    private func currentRow(code: String, quote: Quote?, asOf: DayDate) throws -> ScreenRow {
        let entity = try stock(code)
        let listing = entity?.listing ?? StockListing(
            code: code, name: code, market: .kospi, group: "", isPreferred: false, isSuspended: false,
            commonCode: nil, basePrice: 0, roe: nil, fiscalMonth: nil, marketCap: 0)
        let base = try listing.commonCode.map(stock) ?? entity
        let perShare = try self.quote(code: listing.commonCode ?? code)?.perShare ?? Self.perShare(base)
        let price = entity?.isListed == true ? quote?.price ?? listing.basePrice : 0
        var reported: Reported?
        if let base, let financials = try financialsEntity(base.code)?.financials {
            let common: String? = base.code
            let preferred = try modelContext.fetch(FetchDescriptor<StockEntity>(predicate: #Predicate { $0.commonCode == common && $0.isListed }))
            reported = Self.reported(financials, base: base, totalMarketCap: preferred.reduce(base.marketCap) { $0 + $1.marketCap })
        }
        return row(
            listing, base: base, price: price, perShare: perShare, reported: reported, marketCap: quote?.marketCap,
            dividends: try adjustedRecords(code: code), asOf: asOf)
    }

    /// 전체 시장에서 최근 1년 안에 배당한 종목을 조건으로 거른다.
    public func screen(_ criteria: ScreenCriteria, asOf: DayDate) throws -> ScreenOutput {
        let stocks = Dictionary(uniqueKeysWithValues: try all(StockEntity.self).map { ($0.code, $0) })
        let financials = Dictionary(uniqueKeysWithValues: try all(FinancialsEntity.self).map { ($0.code, $0.financials) })
        var caps: [String: Decimal] = [:]
        for stock in stocks.values where stock.isListed { caps[stock.commonCode ?? stock.code, default: 0] += stock.marketCap }
        var matches: [ScreenRow] = [], unavailable: [ScreenRow] = []
        for (code, records) in try recentPayers(asOf: asOf, stocks: stocks) {
            guard let entity = stocks[code] else { continue }
            let base = entity.commonCode.map { stocks[$0] } ?? entity
            let reported = base.flatMap { Self.reported(financials[$0.code] ?? nil, base: $0, totalMarketCap: caps[$0.code] ?? 0) }
            let row = row(
                entity.listing, base: base, price: entity.basePrice, perShare: Self.perShare(base), reported: reported, dividends: records, asOf: asOf)
            switch criteria.evaluate(row.metrics).overall {
            case .pass: matches.append(row)
            case .unavailable: unavailable.append(row)
            case .fail: break
            }
        }
        return ScreenOutput(matches: matches, unavailable: unavailable)
    }

    private func row(
        _ listing: StockListing, base: StockEntity?, price: Decimal, perShare: PerShare?, reported: Reported?, marketCap: Decimal? = nil,
        dividends: [DividendRecord], asOf: DayDate
    ) -> ScreenRow {
        ScreenRow(
            listing: listing, price: price, roeFiscalMonth: base?.fiscalMonth, dartMonth: reported?.month,
            metrics: MetricsBuilder.make(
                price: price, roe: reported.map(\.roe) ?? base?.roe, perShare: reported?.perShare ?? perShare, marketCap: marketCap ?? listing.marketCap,
                trailing: DividendAnalyzer.trailing(dividends, asOf: asOf), usesCommonStock: listing.commonCode != nil))
    }

    private static func perShare(_ entity: StockEntity?) -> PerShare? {
        guard let eps = entity?.eps, let bps = entity?.bps else { return nil }
        return PerShare(eps: eps, bps: bps)
    }

    private func recentPayers(asOf: DayDate, stocks: [String: StockEntity]) throws -> [String: [DividendRecord]] {
        Dictionary(grouping: try all(DividendEntity.self).compactMap { entity in entity.record?.adjusted(to: stocks[entity.code]?.faceValue) }, by: \.code).filter { code, records in
            guard let stock = stocks[code], stock.isListed, stock.listing.isScreenable else { return false }
            return DividendAnalyzer.trailing(records, asOf: asOf).reported > 0
        }
    }

    // MARK: 전체 수집 대상

    /// 조회 결과에 쓰인 배당 데이터 중 가장 오래된 시각.
    public func oldestDividendsDate() throws -> Date? {
        try all(StockEntity.self).filter { $0.isListed && $0.listing.isScreenable }.compactMap(\.dividendsFetchedAt).min()
    }

    func outdatedCount(before cutoff: Date, asOf: DayDate, financialsRetryBefore: Date?) throws -> Int {
        var codes = Set(try codesNeedingDividends(before: cutoff) + codesNeedingPerShare(before: cutoff, asOf: asOf))
        if let financialsRetryBefore { codes.formUnion(try codesNeedingFinancials(retryBefore: financialsRetryBefore, asOf: asOf)) }
        return codes.count
    }

    func codesNeedingDividends(before cutoff: Date) throws -> [String] {
        try all(StockEntity.self)
            .filter { $0.isListed && $0.listing.isScreenable && ($0.dividendsFetchedAt ?? .distantPast) < cutoff }
            .map(\.code).sorted()
    }

    /// 배당한 종목의 실적 조회 대상. 우선주는 보통주로 바꾸고 중복을 없앤다.
    func codesNeedingPerShare(before cutoff: Date, asOf: DayDate) throws -> [String] {
        let stocks = Dictionary(uniqueKeysWithValues: try all(StockEntity.self).map { ($0.code, $0) })
        let codes = Set(try recentPayers(asOf: asOf, stocks: stocks).keys.map { stocks[$0]?.commonCode ?? $0 })
        return codes.filter { code in stocks[code].map { ($0.perShareFetchedAt ?? .distantPast) < cutoff } ?? false }.sorted()
    }

    /// 배당한 종목 중 새 보고서가 나왔을 회사. 받아 보니 아직 없던 회사는 `retryBefore`가 지나야 다시 묻는다.
    func codesNeedingFinancials(retryBefore: Date, asOf: DayDate) throws -> [String] {
        let stocks = Dictionary(uniqueKeysWithValues: try all(StockEntity.self).map { ($0.code, $0) })
        let known = Dictionary(uniqueKeysWithValues: try all(FinancialsEntity.self).map { ($0.code, $0) })
        let expected = DARTPeriod.expected(asOf: asOf).month
        return Set(try recentPayers(asOf: asOf, stocks: stocks).keys.map { stocks[$0]?.commonCode ?? $0 }).filter { code in
            guard stocks[code]?.settlementMonth == 12 else { return false }
            guard let entity = known[code] else { return true }
            return (entity.month ?? "") < expected && entity.fetchedAt < retryBefore
        }.sorted()
    }

    // MARK: 도우미

    func all<T: PersistentModel>(_ type: T.Type) throws -> [T] { try modelContext.fetch(FetchDescriptor<T>()) }

    func stock(_ code: String) throws -> StockEntity? {
        try modelContext.fetch(FetchDescriptor<StockEntity>(predicate: #Predicate { $0.code == code })).first
    }

    func dividendEntities(_ code: String) throws -> [DividendEntity] {
        try modelContext.fetch(FetchDescriptor<DividendEntity>(predicate: #Predicate { $0.code == code }))
    }

    private func watchItem(_ code: String) throws -> WatchItemEntity? {
        try modelContext.fetch(FetchDescriptor<WatchItemEntity>(predicate: #Predicate { $0.code == code })).first
    }

    enum SyncKey: String { case listings, completed, forcedStart }

    func syncDate(_ key: SyncKey) throws -> Date? { try syncState(key)?.date }

    func setSyncDate(_ date: Date?, for key: SyncKey) throws {
        try updateSyncDate(date, for: key)
        try modelContext.save()
    }

    private func syncState(_ key: SyncKey) throws -> SyncStateEntity? {
        let key = key.rawValue
        return try modelContext.fetch(FetchDescriptor<SyncStateEntity>(predicate: #Predicate { $0.key == key })).first
    }

    private func updateSyncDate(_ date: Date?, for key: SyncKey) throws {
        switch (try syncState(key), date) {
        case (let state?, let date?): state.date = date
        case (let state?, nil): modelContext.delete(state)
        case (nil, let date?): modelContext.insert(SyncStateEntity(key: key.rawValue, date: date))
        case (nil, nil): break
        }
    }
}
