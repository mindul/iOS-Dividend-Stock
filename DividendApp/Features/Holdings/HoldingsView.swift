import DividendCore
import DividendStore
import SwiftUI

struct HoldingsView: View {
    @Environment(AppModel.self) private var app
    @State private var isSearching = false

    var body: some View {
        NavigationStack {
            List {
                StatusSection()
                if app.holdings.isEmpty && app.isLoaded {
                    SquirrelEmptyView(title: "아직 보유 종목이 없습니다", message: "산 배당주를 추가해 보세요.") {
                        Button("종목 추가") { isSearching = true }.buttonStyle(.borderedProminent).tint(.buttonFill)
                    }
                    .listRowBackground(Color.clear)
                }
                if !app.holdings.isEmpty {
                    Section {
                        ForEach(app.holdings) { row in
                            NavigationLink { HoldingDetailView(listing: row.listing) } label: { HoldingRowView(row: row) }
                        }
                    }
                }
                if !app.soldOut.isEmpty {
                    Section("모두 판 종목") {
                        ForEach(app.soldOut, id: \.code) { listing in
                            NavigationLink(listing.name) { HoldingDetailView(listing: listing) }
                        }
                    }
                }
            }
            .navigationTitle("보유")
            .toolbar { Button("종목 추가", systemImage: "plus") { isSearching = true } }
            .refreshable { await app.refresh(force: true) }
            .sheet(isPresented: $isSearching) { AddTradeSheet() }
        }
    }
}

private struct HoldingRowView: View {
    @Environment(AppModel.self) private var app
    let row: HoldingRow

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(row.listing.name).font(.headline)
                Spacer()
                Text("\(row.position.quantity.formatted())주").monospacedDigit()
            }
            ViewThatFits(in: .horizontal) {
                HStack { profit; Spacer(minLength: 12); yield }
                VStack(alignment: .leading) { profit; yield }
            }
            .font(.subheadline).monospacedDigit()
            if app.failedCodes.contains(row.id) {
                Label("이번 갱신 실패", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var profit: some View {
        if let profit = row.profit, let rate = row.profitRate {
            Text("\(Formatting.signedWon(profit)) (\(Formatting.percent(abs(rate))))").foregroundStyle(Color.change(profit))
        } else {
            Text("시세 없음").foregroundStyle(.secondary)
        }
    }

    private var yield: some View {
        Text("매입가 대비 배당 \(row.yieldOnCost.map(Formatting.percent) ?? "–")").foregroundStyle(.secondary)
    }
}

/// 종목을 찾은 뒤 바로 매수 기록으로 이어진다.
struct AddTradeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selected: StockListing?

    var body: some View {
        if let selected {
            TradeForm(listing: selected, editing: nil)
        } else {
            StockSearchView { selected = $0 }
        }
    }
}
