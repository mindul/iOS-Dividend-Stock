import DividendCore
import DividendStore
import SwiftUI

struct HoldingsView: View {
    @Environment(AppModel.self) private var app
    @State private var isSearching = false
    @State private var editing = ListEditing()

    private var codes: Set<String> { Set(app.holdings.map(\.id) + app.soldOut.map(\.code)) }

    var body: some View {
        NavigationStack {
            List(selection: $editing.selection) {
                StatusSection()
                if app.holdings.isEmpty && app.isLoaded {
                    MascotEmptyView(title: "아직 보유 종목이 없습니다", message: "산 배당주를 추가해 보세요.") {
                        Button("종목 추가") { isSearching = true }.buttonStyle(.borderedProminent).tint(.buttonFill)
                    }
                    .listRowBackground(Color.clear)
                }
                if let total = HoldingTotal(app.holdings), !editing.isActive { HoldingTotalSection(total: total) }
                if !app.holdings.isEmpty {
                    Section {
                        ForEach(app.holdings) { row in
                            EditableLink(isEditing: editing.isActive) { HoldingDetailView(listing: row.listing) } label: { HoldingRowView(row: row) }
                        }
                    }
                }
                if !app.soldOut.isEmpty {
                    Section("모두 판 종목") {
                        ForEach(app.soldOut, id: \.code) { listing in
                            EditableLink(isEditing: editing.isActive) { HoldingDetailView(listing: listing) } label: { Text(listing.name) }
                        }
                    }
                }
            }
            .modifier(EditableList(
                editing: $editing, title: "보유", codes: codes, question: "거래 기록을 모두 삭제할까요?",
                warning: "선택한 종목의 매수·매도 기록이 모두 지워지며 되돌릴 수 없습니다. 주식을 판 것이라면 삭제하지 말고 매도를 기록하세요.",
                addTitle: "종목 추가", add: { isSearching = true }, delete: app.deleteHoldings))
            .refreshable { await app.refresh(force: true) }
            .sheet(isPresented: $isSearching) { AddTradeSheet() }
        }
    }
}

private struct HoldingTotalSection: View {
    let total: HoldingTotal

    var body: some View {
        Section {
            ValueRow(title: "총 매입금액", value: Formatting.won(total.cost))
            ValueRow(title: "총 평가금액", value: total.value.map(Formatting.won) ?? "시세 없음")
            if let profit = total.profit {
                ValueRow(
                    title: "전체 손익", value: Formatting.signedWon(profit) + (total.profitRate.map { " (\(Formatting.percent(abs($0))))" } ?? ""),
                    color: .change(profit))
            }
        } footer: {
            if total.unpricedCount > 0 { Text("시세가 없는 \(total.unpricedCount)종목은 평가금액과 손익에서 뺐습니다.") }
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
