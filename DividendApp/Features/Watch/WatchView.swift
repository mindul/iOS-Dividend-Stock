import DividendCore
import DividendStore
import SwiftUI

struct WatchView: View {
    @Environment(AppModel.self) private var app
    @State private var isSearching = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                StatusSection()
                if app.watch.isEmpty && app.isLoaded {
                    SquirrelEmptyView(title: "관심종목이 없습니다", message: "추천 탭에서 ☆을 누르거나 직접 찾아 추가하세요.") {
                        Button("종목 찾기") { isSearching = true }.buttonStyle(.borderedProminent).tint(.buttonFill)
                    }
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(app.watch) { item in
                            NavigationLink { StockDetailView(row: item.row) } label: { WatchRowView(item: item) }
                        }
                    } footer: {
                        Text(app.criteria.limits.isEmpty ? "추천 탭에서 조건을 넣으면 충족 여부를 판정합니다." : "추천 탭의 조건으로 판정합니다. ✓ 충족, ✗ 미충족, – 값 없음")
                    }
                }
            }
            .navigationTitle("관심")
            .toolbar { Button("관심종목 추가", systemImage: "plus") { isSearching = true } }
            .refreshable { await app.refresh(force: true) }
            .sheet(isPresented: $isSearching) {
                StockSearchView { listing in
                    isSearching = false
                    guard !app.watchCodes.contains(listing.code) else { return }
                    Task {
                        do { try await app.toggleWatch(code: listing.code) } catch { self.error = ErrorText.describe(error) }
                        await app.refresh(force: false)
                    }
                }
            }
            .errorAlert($error)
        }
    }
}

private struct WatchRowView: View {
    @Environment(AppModel.self) private var app
    let item: WatchRow

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(item.row.listing.name).font(.headline)
                Spacer()
                if !item.result.verdicts.isEmpty { Text("\(item.result.passCount)/\(item.result.verdicts.count) 충족").foregroundStyle(.secondary) }
            }
            Text(price).font(.subheadline).monospacedDigit()
            FlowText(parts: CriterionKind.allCases.filter { $0 != .marketCap || item.result.verdicts[$0] != nil }.map(part))
                .font(.subheadline)
            if let date = item.quoteDate, item.isListed {
                Text("시세 기준 \(date.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary)
            }
            if app.failedCodes.contains(item.id) {
                Label("이번 갱신 실패", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary)
            }
            if item.reachedTarget { Label("목표 매수가 도달", systemImage: "target").font(.subheadline).foregroundStyle(.tint) }
            if !item.entry.memo.isEmpty { Text(item.entry.memo).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
        }
        .accessibilityElement(children: .combine)
    }

    private var price: String {
        guard item.isListed, item.row.price > 0 else { return "시세 없음" }
        return Formatting.won(item.row.price) + (item.hasQuote ? "" : " (기준가)")
    }

    private func part(_ kind: CriterionKind) -> String {
        let value = Formatting.metric(item.row.metrics.values[kind] ?? .unavailable, kind: kind)
        let mark = switch item.result.verdicts[kind] {
        case .pass: " ✓"
        case .fail: " ✗"
        case .unavailable: value == "–" ? "" : " –"
        case nil: ""
        }
        return "\(kind == .dividendYield ? "배당" : kind.title) \(value)\(mark)"
    }
}

/// 항목 중간에서 줄이 바뀌지 않게 한다.
private struct FlowText: View {
    let parts: [String]
    var body: some View {
        Text(parts.map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }.joined(separator: "   ")).monospacedDigit().foregroundStyle(.secondary)
    }
}
