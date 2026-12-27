import DividendCore
import DividendStore
import SwiftUI

struct StockDetailView: View {
    @Environment(AppModel.self) private var app
    let row: ScreenRow
    @State private var memo = ""
    @State private var target = ""
    @State private var isTrading = false
    @State private var error: String?
    @State private var detail: StockDetail?
    @State private var quoteError: String?
    @State private var fundamentals: Fundamentals?
    @FocusState private var isFocused: Bool

    private var watched: WatchRow? { app.watch.first { $0.id == row.id } }
    private var current: ScreenRow { watched?.row ?? detail?.row ?? row }
    /// 빈 ROE, PER, PBR을 네이버 증권 값으로 채운 결과와 채운 항목.
    private var shown: (metrics: StockMetrics, filled: Set<CriterionKind>) {
        fundamentals.map { current.metrics.filling(from: $0, price: current.price) } ?? (current.metrics, [])
    }
    private var quoteDate: Date? { watched?.quoteDate ?? detail?.quoteDate }

    var body: some View {
        List {
            Section {
                ValueRow(title: "가격", value: current.price > 0 ? Formatting.won(current.price) : "시세 없음")
                ForEach(CriterionKind.allCases, id: \.self) { kind in
                    ValueRow(title: kind.title, value: Formatting.metric(shown.metrics.values[kind] ?? .unavailable, kind: kind))
                }
                NaverLink(listing: row.listing)
            } footer: {
                Text(notes)
            }
            if watched != nil {
                Section("관심 메모") {
                    LabeledContent("목표 매수가") {
                        GroupedNumberField("없음", text: $target, label: "목표 매수가").focused($isFocused)
                    }
                    TextField("메모", text: $memo, axis: .vertical).focused($isFocused)
                    Button("메모 저장", action: saveWatch).disabled(!isTargetValid || !hasChanges)
                }
            }
            Section { Button("매수/매도 기록", systemImage: "cart.badge.plus") { isTrading = true } }
            DividendHistorySection(listing: row.listing)
        }
        .navigationTitle(row.listing.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { WatchStar(code: row.id, name: row.listing.name) }
        .keyboardDoneButton($isFocused)
        .onChange(of: watched?.entry, initial: true) { _, entry in
            memo = entry?.memo ?? ""
            target = entry?.targetPrice.map { "\($0)" } ?? ""
        }
        .sheet(isPresented: $isTrading) { TradeForm(listing: row.listing, editing: nil) }
        .errorAlert($error)
        .task(id: row.id) { await loadQuote() }
    }

    private var notes: String {
        var lines: [String] = []
        if let date = quoteDate {
            lines.append("현재가 \(date.formatted(date: .abbreviated, time: .shortened)) 조회")
        } else {
            lines.append("가격은 종목 목록의 전 거래일 종가 기준")
        }
        if let quoteError { lines.append("현재가를 받지 못했습니다. \(quoteError)") }
        let filled = shown.filled, ratios = [CriterionKind.per, .pbr].filter(filled.contains)
        if ratios.count < 2 { lines.append("\(ratios.isEmpty ? "PER·PBR은" : ratios == [.per] ? "PBR은" : "PER은") 최근 결산 실적 기준") }
        if !filled.contains(.roe), let month = monthText(current.roeFiscalMonth) { lines.append("ROE 실적 기준 \(month)") }
        if filled.contains(.roe) { lines.append("ROE는 네이버 증권 값\(monthText(fundamentals?.roeMonth).map { " (\($0) 실적)" } ?? "")") }
        if !ratios.isEmpty {
            lines.append("\(ratios.map(\.title).joined(separator: "·"))은 네이버 증권의 실적으로 계산\(monthText(fundamentals?.perShareMonth).map { " (\($0) 실적)" } ?? "")")
        }
        if !filled.isEmpty { lines.append("네이버 증권 값은 추천·관심 판정에는 쓰지 않습니다.") }
        if current.metrics.usesCommonStock { lines.append("ROE, PER, PBR은 보통주 실적 기준") }
        if current.metrics.hasOutlier, let yield = current.metrics.reportedYield {
            lines.append("일시적으로 큰 배당이 있어 평소 수준으로 계산했습니다. 포함하면 \(Formatting.percent(yield))")
        }
        return lines.joined(separator: "\n")
    }

    private func monthText(_ month: String?) -> String? {
        guard let month, month.count == 6 else { return nil }
        return "\(month.prefix(4))년 \(Int(month.suffix(2)) ?? 0)월"
    }

    private var isTargetValid: Bool { target.isEmpty || NumberInput.decimal(target) != nil }
    private var hasChanges: Bool { memo != watched?.entry.memo || NumberInput.decimal(target) != watched?.entry.targetPrice }

    private func loadQuote() async {
        detail = await app.stockDetail(code: row.id)
        do {
            try await app.refreshDetail(code: row.id)
            quoteError = nil
        } catch {
            if Task.isCancelled { return }
            quoteError = ErrorText.describe(error)
        }
        detail = await app.stockDetail(code: row.id)
        fundamentals = await app.missingFundamentals(for: current)
    }

    private func saveWatch() {
        guard var entry = watched?.entry else { return }
        entry.memo = memo
        entry.targetPrice = NumberInput.decimal(target)
        dismissKeyboard()
        Task { [entry] in do { try await app.saveWatch(entry) } catch { self.error = ErrorText.describe(error) } }
    }
}
