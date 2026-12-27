import DividendCore
import DividendStore
import SwiftUI

struct HoldingDetailView: View {
    @Environment(AppModel.self) private var app
    let listing: StockListing
    @State private var trades: [TradeEntry] = []
    @State private var faceChange: FaceChange?
    @State private var form: TradeFormTarget?
    @State private var error: String?

    private var row: HoldingRow? { app.holdings.first { $0.id == listing.code } }

    var body: some View {
        List {
            if let faceChange, faceChange.affects(trades) {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("\(faceChange.title)이 있었습니다", systemImage: "exclamationmark.triangle").font(.headline)
                        Text(faceChange.advice).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            if let row {
                Section {
                    ValueRow(title: "수량", value: "\(row.position.quantity.formatted())주")
                    ValueRow(title: "평균 매입가", value: Formatting.won(row.position.averagePrice))
                    ValueRow(title: "현재가", value: row.price.map(Formatting.won) ?? "시세 없음")
                    if let profit = row.profit { ValueRow(title: "평가손익", value: Formatting.signedWon(profit), color: .change(profit)) }
                    ValueRow(title: "매입가 대비 배당수익률", value: row.yieldOnCost.map(Formatting.percent) ?? "–")
                    NaverLink(listing: listing)
                } footer: {
                    if let date = row.quoteDate { Text("시세 기준 \(date.formatted(date: .abbreviated, time: .shortened))") }
                }
            }
            Section("거래 기록") {
                ForEach(trades.reversed()) { trade in
                    Button { form = TradeFormTarget(editing: trade) } label: { TradeRow(trade: trade) }
                        .buttonStyle(.plain)
                        .swipeActions { Button("삭제", role: .destructive) { delete(trade) } }
                        .contextMenu { Button("삭제", systemImage: "trash", role: .destructive) { delete(trade) } }
                }
                Button("거래 추가", systemImage: "plus") { form = TradeFormTarget(editing: nil) }
            }
            DividendHistorySection(listing: listing)
        }
        .navigationTitle(listing.name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: app.isRefreshing) { await load() }
        .sheet(item: $form, onDismiss: { Task { await load() } }) { TradeForm(listing: listing, editing: $0.editing) }
        .errorAlert($error)
    }

    private func load() async {
        trades = (try? await app.store.trades(code: listing.code)) ?? []
        let current = row?.listing ?? listing
        faceChange = FaceChange(records: (try? await app.store.dividendRecords(code: listing.code)) ?? [], current: current.faceValue)
    }

    private func delete(_ trade: TradeEntry) {
        Task {
            do { try await app.deleteTrade(id: trade.id) } catch {
                self.error = "이 기록을 지우면 " + ErrorText.describe(error)
            }
            await load()
        }
    }
}

struct TradeFormTarget: Identifiable {
    let id = UUID()
    let editing: TradeEntry?
}

private struct TradeRow: View {
    let trade: TradeEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(trade.side == .buy ? "매수" : "매도").font(.headline)
                Spacer()
                Text("\(trade.quantity.formatted())주 × \(Formatting.won(trade.price))").monospacedDigit()
            }
            Text([Formatting.day(trade.date), trade.memo].compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityHint("두 번 탭하면 수정합니다")
    }
}
