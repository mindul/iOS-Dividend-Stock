import DividendCore
import DividendStore
import SwiftUI

struct WatchView: View {
    @Environment(AppModel.self) private var app
    @State private var isSearching = false
    @State private var error: String?
    @State private var editMode = EditMode.inactive
    @State private var selection: Set<String> = []
    @State private var isConfirming = false

    private var isEditing: Bool { editMode.isEditing }
    /// 편집하는 동안 목록에서 사라진 종목은 뺀다.
    private var selected: Set<String> { selection.intersection(app.watchCodes) }

    var body: some View {
        NavigationStack {
            List(selection: $selection) {
                StatusSection()
                if app.watch.isEmpty && app.isLoaded {
                    MascotEmptyView(title: "관심종목이 없습니다", message: "추천 탭에서 ☆을 누르거나 직접 찾아 추가하세요.") {
                        Button("종목 찾기") { isSearching = true }.buttonStyle(.borderedProminent).tint(.buttonFill)
                    }
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(app.watch) { item in
                            // 편집 중의 링크는 비활성 상태로 흐려지므로 내용만 보여준다.
                            if isEditing {
                                WatchRowView(item: item)
                            } else {
                                NavigationLink { StockDetailView(row: item.row) } label: { WatchRowView(item: item) }
                            }
                        }
                    } footer: {
                        Text(app.criteria.limits.isEmpty ? "추천 탭에서 조건을 넣으면 충족 여부를 판정합니다." : "추천 탭의 조건으로 판정합니다. ✓ 충족, ✗ 미충족, – 값 없음")
                    }
                }
            }
            .environment(\.editMode, $editMode)
            .navigationTitle(isEditing ? (selected.isEmpty ? "종목 선택" : "\(selected.count)개 선택") : "관심")
            .toolbar { toolbar }
            .onChange(of: app.watch.isEmpty) { _, isEmpty in if isEmpty { endEditing() } }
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

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if isEditing {
            ToolbarItem(placement: .topBarLeading) {
                let isAll = selected == app.watchCodes
                Button(isAll ? "전체 해제" : "전체 선택") { selection = isAll ? [] : app.watchCodes }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("삭제", systemImage: "trash", role: .destructive) { isConfirming = true }
                    .disabled(selected.isEmpty)
                    .confirmationDialog("관심종목에서 삭제할까요?", isPresented: $isConfirming, titleVisibility: .visible) {
                        Button("\(selected.count)개 삭제", role: .destructive, action: deleteSelected)
                    } message: {
                        Text("메모와 목표 매수가도 함께 지워집니다. 보유 기록은 그대로 남습니다.")
                    }
            }
            ToolbarItem(placement: .topBarTrailing) { Button("완료", action: endEditing) }
        } else {
            if !app.watch.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Button("편집") {
                        selection = []
                        withAnimation { editMode = .active }
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) { Button("관심종목 추가", systemImage: "plus") { isSearching = true } }
        }
    }

    private func endEditing() {
        selection = []
        withAnimation { editMode = .inactive }
    }

    private func deleteSelected() {
        let codes = selected
        Task {
            do {
                try await app.deleteWatch(codes: codes)
                endEditing()
            } catch { self.error = ErrorText.describe(error) }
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
