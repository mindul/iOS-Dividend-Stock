import DividendCore
import Foundation
import SwiftData

public struct HoldingRow: Identifiable, Sendable {
    public var id: String { listing.code }
    public let listing: StockListing
    public let position: Position
    /// 상장폐지됐거나 아직 받지 못했으면 nil.
    public let price: Decimal?
    public let quoteDate: Date?
    /// 매입가 대비 배당수익률.
    public let yieldOnCost: Decimal?

    public var profit: Decimal? { price.map { ($0 - position.averagePrice) * Decimal(position.quantity) } }
    public var profitRate: Decimal? {
        guard let price, position.averagePrice > 0 else { return nil }
        return (price / position.averagePrice - 1) * 100
    }
}

/// 보유 종목 전체의 합계.
public struct HoldingTotal: Equatable, Sendable {
    public let cost: Decimal
    /// 시세가 있는 종목만 더한다. 하나도 없으면 nil.
    public let value, profit, profitRate: Decimal?
    public let unpricedCount: Int

    public init?(_ rows: [HoldingRow]) {
        guard !rows.isEmpty else { return nil }
        func total(_ rows: [HoldingRow], _ amount: (HoldingRow) -> Decimal) -> Decimal {
            var sum = rows.reduce(Decimal(0)) { $0 + amount($1) }, rounded = Decimal()
            NSDecimalRound(&rounded, &sum, 0, .plain)
            return rounded
        }
        let priced = rows.filter { $0.price != nil }
        let pricedCost = total(priced) { $0.position.averagePrice * Decimal($0.position.quantity) }
        let value = total(priced) { ($0.price ?? 0) * Decimal($0.position.quantity) }
        cost = total(rows) { $0.position.averagePrice * Decimal($0.position.quantity) }
        self.value = priced.isEmpty ? nil : value
        profit = priced.isEmpty ? nil : value - pricedCost
        profitRate = pricedCost > 0 ? (value - pricedCost) / pricedCost * 100 : nil
        unpricedCount = rows.count - priced.count
    }
}

public struct ScheduleItem: Identifiable, Hashable, Sendable {
    public let code, name: String
    public let kind: NotificationEvent.Kind
    public let date: DayDate
    /// 지급 항목의 세후 금액.
    public let net: Decimal?
    public let isAmountKnown, isEstimated: Bool
    /// 일시적으로 컸던 배당을 평소 수준으로 낮춘 추정.
    public let isOutlierAdjusted: Bool
    /// 분기배당으로 바꾼 회사라 결산배당을 낮춘 추정.
    public let isSwitchAdjusted: Bool
    /// 휴장일 목록이 없는 연도라 날짜가 다를 수 있다.
    public let isApproximate: Bool
    /// 같은 날 지급되는 배당을 구분한다. 매수일 항목은 nil.
    public let source: DividendKey?

    public var id: String { "\(code)-\(kind.rawValue)-\(date.compact)-\(isEstimated)-\(sourceText)" }
    var sourceText: String { source.map { "\($0.recordDate.compact)\($0.kind.rawValue)" } ?? "" }
}

public struct MonthBar: Identifiable, Hashable, Sendable {
    public let year, month: Int
    public let confirmed, estimated: Decimal
    public var id: Int { year * 100 + month }
}

public struct DividendDashboard: Sendable {
    /// 지난 12개월 동안 받은 배당.
    public let received: ForecastSummary
    public let summary: ForecastSummary
    public let months: [MonthBar]
    public let schedule: [ScheduleItem]

    /// 금액이 발표된 일정만 알린다. 미정인 배당은 기준일도 바뀔 수 있다.
    public var notificationEvents: [NotificationEvent] {
        schedule.filter { $0.isAmountKnown && !$0.isEstimated }
            .map { NotificationEvent(code: $0.code, name: $0.name, kind: $0.kind, date: $0.date, net: $0.net, source: $0.sourceText) }
    }
}

/// 배당·보유·관심 화면을 한 번에 그리는 데 필요한 값.
struct PortfolioSnapshot: Sendable {
    let holdings: [HoldingRow]
    let soldOut: [StockListing]
    let dashboard: DividendDashboard
    let criteria: ScreenCriteria
    let watch: [WatchRow]
}

extension MarketStore {
    /// 메인 스레드에서 바로 부르면 ModelActor가 메인에서 실행되어 화면이 멈춘다. 오래 걸리는 조회는 이 함수로 부른다.
    nonisolated func inBackground<T: Sendable>(_ work: @escaping @Sendable (isolated MarketStore) throws -> T) async throws -> T {
        try await Task.detached { try await work(self) }.value
    }

    func snapshot(asOf: DayDate, taxRate: Decimal, calendar: TradingCalendar) throws -> PortfolioSnapshot {
        let criteria = try criteria()
        let entries = Dictionary(uniqueKeysWithValues: try watchEntries().map { ($0.code, $0) })
        let watch = try watchRows(asOf: asOf).compactMap { row -> WatchRow? in
            guard let entry = entries[row.id] else { return nil }
            return WatchRow(
                entry: entry, row: row, result: criteria.evaluate(row.metrics),
                isListed: try isListed(code: row.id), quoteDate: try quote(code: row.id)?.fetchedAt)
        }
        return PortfolioSnapshot(
            holdings: try holdingRows(asOf: asOf), soldOut: try soldOutListings(),
            dashboard: try dashboard(asOf: asOf, taxRate: taxRate, calendar: calendar), criteria: criteria,
            watch: watch.enumerated()
                .sorted { ($1.element.result.passCount, $0.offset) < ($0.element.result.passCount, $1.offset) }
                .map(\.element))
    }

    public func holdingRows(asOf: DayDate) throws -> [HoldingRow] {
        try Dictionary(grouping: trades(code: nil), by: \.code).compactMap { code, trades in
            let position = try PositionCalculator.position(trades)
            guard position.quantity > 0 else { return nil }
            let quote = try isListed(code: code) ? quote(code: code) : nil
            let trailing = DividendAnalyzer.trailing(try dividendRecords(code: code), asOf: asOf)
            return HoldingRow(
                listing: try knownListing(code), position: position, price: quote?.price, quoteDate: quote?.fetchedAt,
                yieldOnCost: position.averagePrice > 0 && trailing.normalized > 0 ? trailing.normalized / position.averagePrice * 100 : nil)
        }
        .sorted { $0.listing.name < $1.listing.name }
    }

    /// 모두 판 종목. 거래 기록을 고칠 수 있도록 따로 보여준다.
    public func soldOutListings() throws -> [StockListing] {
        try Dictionary(grouping: trades(code: nil), by: \.code)
            .filter { try PositionCalculator.position($0.value).quantity == 0 }
            .map { try knownListing($0.key) }
            .sorted { $0.name < $1.name }
    }

    public func dashboard(asOf: DayDate, taxRate: Decimal, calendar: TradingCalendar) throws -> DividendDashboard {
        let tradesByCode = Dictionary(grouping: try trades(code: nil), by: \.code)
        var payments: [ExpectedPayment] = [], received: [ExpectedPayment] = [], schedule: Set<ScheduleItem> = []
        for code in try trackedCodes() {
            let name = try knownListing(code).name, records = try dividendRecords(code: code), trades = tradesByCode[code] ?? []
            let forecast = try DividendForecaster.forecast(records: records, trades: trades, asOf: asOf, taxRate: taxRate, calendar: calendar)
            payments += forecast.payments
            received += try DividendForecaster.received(records: records, trades: trades, asOf: asOf, taxRate: taxRate, calendar: calendar).payments
            for payment in forecast.payments {
                guard let date = payment.payDate else { continue }
                schedule.insert(ScheduleItem(
                    code: code, name: name, kind: .payment, date: date, net: payment.net,
                    isAmountKnown: true, isEstimated: payment.isEstimated, isOutlierAdjusted: payment.isOutlierAdjusted,
                    isSwitchAdjusted: payment.isSwitchAdjusted, isApproximate: false,
                    source: DividendKey(recordDate: payment.recordDate, kind: payment.kind)))
            }
            // 다 팔고 관심에도 없는 종목은 매수일을 알릴 필요가 없다.
            let isWatched = try all(WatchItemEntity.self).contains { $0.code == code }
            guard try isWatched || PositionCalculator.position(trades).quantity > 0 else { continue }
            for (recordDate, sameDay) in Dictionary(grouping: records, by: \.recordDate) {
                let date = calendar.lastBuyDate(recordDate: recordDate)
                guard date >= asOf else { continue }
                schedule.insert(ScheduleItem(
                    code: code, name: name, kind: .lastBuy, date: date, net: nil, isAmountKnown: sameDay.contains { $0.amount > 0 },
                    isEstimated: false, isOutlierAdjusted: false, isSwitchAdjusted: false, isApproximate: calendar.isApproximate(recordDate), source: nil))
            }
        }
        let summary = ForecastSummary(payments: payments)
        let months = (0...12).map { offset in
            let index = asOf.year * 12 + asOf.month - 1 + offset
            let (year, month) = (index / 12, index % 12 + 1), net = summary.net(year: year, month: month)
            return MonthBar(year: year, month: month, confirmed: net.confirmed, estimated: net.estimated)
        }
        return DividendDashboard(
            received: ForecastSummary(payments: received), summary: summary, months: months,
            schedule: schedule.sorted { ($0.date, $0.name, $0.id) < ($1.date, $1.name, $1.id) })
    }

    func knownListing(_ code: String) throws -> StockListing {
        try listing(code: code) ?? StockListing(
            code: code, name: code, market: .kospi, group: "", isPreferred: false, isSuspended: false,
            commonCode: nil, basePrice: 0, roe: nil, fiscalMonth: nil, marketCap: 0)
    }

    // MARK: 백업

    public func exportBackup(taxRate: Decimal) throws -> BackupFile {
        let overrides = try modelContext.fetch(FetchDescriptor<DividendEntity>(predicate: #Predicate { $0.overrideAmount != nil }))
            .sorted { $0.key < $1.key }
            .compactMap { entity -> DividendOverride? in
                guard let amount = entity.overrideAmount, let date = DayDate(parsing: entity.recordDate), let kind = DividendKind(rawValue: entity.kind) else { return nil }
                return DividendOverride(code: entity.code, recordDate: date, kind: kind, amount: amount, payDate: entity.overridePayDate.flatMap(DayDate.init(parsing:)),
                    hidesPayDate: entity.hidesPayDate ? true : nil)
            }
        return BackupFile(trades: try trades(code: nil), watchItems: try watchEntries(), overrides: overrides, criteria: try criteria(), taxRate: taxRate)
    }

    /// 현재 기록을 백업 내용으로 바꾼다. 파일이 잘못됐거나 저장에 실패하면 아무것도 바꾸지 않는다.
    public func importBackup(_ backup: BackupFile) throws {
        try backup.validate()
        do {
            var trades = Dictionary(uniqueKeysWithValues: try all(TradeEntity.self).map { ($0.id, $0) })
            for entry in backup.trades {
                if let old = trades.removeValue(forKey: entry.id) { old.update(entry) } else { modelContext.insert(TradeEntity(entry)) }
            }
            trades.values.forEach(modelContext.delete)

            var watched = Dictionary(uniqueKeysWithValues: try all(WatchItemEntity.self).map { ($0.code, $0) })
            for entry in backup.watchItems {
                if let old = watched.removeValue(forKey: entry.code) {
                    old.memo = entry.memo
                    old.targetPrice = entry.targetPrice
                    old.createdAt = entry.createdAt
                } else {
                    modelContext.insert(WatchItemEntity(entry))
                }
            }
            watched.values.forEach(modelContext.delete)

            var dividends = Dictionary(uniqueKeysWithValues: try all(DividendEntity.self).map { ($0.key, $0) })
            for entity in dividends.values where entity.overrideAmount != nil {
                entity.overrideAmount = nil
                entity.overridePayDate = nil
                entity.hidesPayDate = false
            }
            for item in backup.overrides {
                let key = DividendEntity.key(item.code, item.recordDate, item.kind)
                let entity = dividends[key] ?? DividendEntity(code: item.code, recordDate: item.recordDate, kind: item.kind)
                if dividends.updateValue(entity, forKey: key) == nil { modelContext.insert(entity) }
                entity.overrideAmount = item.amount
                entity.overridePayDate = item.payDate?.compact
                entity.hidesPayDate = item.hidesPayDate ?? false
            }
            for entity in dividends.values where entity.apiAmount == nil && entity.overrideAmount == nil { modelContext.delete(entity) }

            try replaceCriteria(backup.criteria)
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
    }
}
