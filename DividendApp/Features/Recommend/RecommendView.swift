import DividendCore
import DividendStore
import SwiftUI

struct RecommendView: View {
    @Environment(RecommendModel.self) private var model
    @Environment(AppModel.self) private var app
    @State private var search: Task<Void, Never>?
    @State private var asksRedownload = false
    @FocusState private var isFocused: Bool

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            List {
                if !app.hasCredentials { StatusSection() }
                Section {
                    ForEach(CriterionKind.allCases, id: \.self) { kind in
                        CriterionField(kind: kind, text: text(kind), error: model.errors[kind], focus: $isFocused)
                    }
                    if let progress = model.progress {
                        SyncProgressView(progress: progress, steps: app.hasDARTKey ? 4 : 3) { search?.cancel() }
                    } else {
                        HStack {
                            Button("초기화") { dismissKeyboard(); run { await model.reset(); await app.reload() } }.buttonStyle(.bordered)
                            Spacer()
                            if model.isSearching { ProgressView().accessibilityLabel("조회 중") }
                            Button("조회") { dismissKeyboard(); run { await model.search(); await app.reload() } }.buttonStyle(.borderedProminent).tint(.buttonFill)
                        }
                        .disabled(model.isSearching)
                    }
                } header: {
                    Text("조건")
                } footer: {
                    Text("비워 두면 상관없음입니다. 관심종목도 같은 조건으로 판정합니다.")
                }
                if let message = model.message { Section { Label(message, systemImage: "info.circle").font(.subheadline) } }
                if model.output != nil, model.outdatedCount > 0, model.progress == nil {
                    Section {
                        Text("\(model.outdatedCount.formatted())종목의 데이터를 새로 받을 수 있습니다. 지금은 저장된 데이터로 조회했습니다.").font(.subheadline)
                        Button("이어서 받기", systemImage: "arrow.down.circle") { run { await model.search(allowsDownload: true); await app.reload() } }
                            .disabled(model.isSearching)
                    }
                }
                if let output = model.output { results(output) }
            }
            .navigationTitle("추천배당주")
            .scrollDismissesKeyboard(.interactively)
            .keyboardDoneButton($isFocused)
            .task { await model.load() }
            .onChange(of: model.progress != nil) { _, isSyncing in UIApplication.shared.isIdleTimerDisabled = isSyncing }
            .alert("전 종목 데이터를 받습니다", isPresented: $model.needsDownloadConsent) {
                Button("받기") { run { await model.search(allowsDownload: true); await app.reload() } }
                Button("취소", role: .cancel) {}
            } message: {
                Text("\(app.hasDARTKey ? "약 12분" : "약 7분") 걸리며 앱을 열어 두어야 합니다. 중간에 멈춰도 다음에 이어서 받습니다.")
            }
        }
    }

    private func text(_ kind: CriterionKind) -> Binding<String> {
        Binding(get: { model.texts[kind] ?? "" }, set: { model.texts[kind] = $0 })
    }

    private func run(_ work: @escaping @MainActor () async -> Void) { search = Task { await work() } }

    @ViewBuilder private func results(_ output: ScreenOutput) -> some View {
        @Bindable var model = model
        Section {
            if output.matches.isEmpty { Text("조건에 맞는 배당주가 없습니다. 조건을 완화해 보세요.").foregroundStyle(.secondary) }
            ForEach(model.rows) { StockResultRow(row: $0) }
        } header: {
            HStack {
                Text("결과 \(output.matches.count.formatted())종목")
                Spacer()
                // 기본 메뉴 선택기는 글자가 크면 두 줄이 되므로 이름표를 직접 그린다.
                Menu {
                    Picker("정렬", selection: $model.sort) { ForEach(RecommendSort.allCases, id: \.self) { Text($0.title).tag($0) } }
                } label: {
                    HStack(spacing: 4) {
                        OneLineText(model.sort.title)
                        Image(systemName: "chevron.up.chevron.down").font(.caption).accessibilityHidden(true)
                    }
                }
                .accessibilityLabel("정렬")
                .accessibilityValue(model.sort.title)
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if let date = model.updatedAt { Text("배당 데이터 기준 \(date.formatted(date: .abbreviated, time: .omitted))") }
                if let date = model.listingsAt { Text("가격은 \(date.formatted(date: .abbreviated, time: .omitted))에 받은 기준가라 현재가와 다를 수 있습니다.") }
                Text("입력한 조건에 맞는 종목이며 매수 권유가 아닙니다.")
            }
        }
        if !output.unavailable.isEmpty {
            Section { DisclosureGroup("값이 없어 제외 \(output.unavailable.count.formatted())종목") { ForEach(model.unavailableRows) { StockResultRow(row: $0) } } }
        }
        Section {
            Button("데이터 새로 받기", systemImage: "arrow.clockwise") { asksRedownload = true }
                .disabled(model.isSearching)
                .confirmationDialog("전 종목 데이터를 새로 받을까요?", isPresented: $asksRedownload, titleVisibility: .visible) {
                    Button("새로 받기") { run { await model.search(allowsDownload: true, force: true); await app.reload() } }
                } message: {
                    Text("약 7분 걸리며 앱을 열어 두어야 합니다.")
                }
        }
    }
}

private struct CriterionField: View {
    let kind: CriterionKind
    @Binding var text: String
    let error: String?
    var focus: FocusState<Bool>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(kind.title)
                Spacer(minLength: 12)
                Group {
                    if kind == .marketCap { GroupedNumberField("상관없음", text: $text, label: "\(kind.title) \(kind.suffix)") } else { TextField("상관없음", text: $text) }
                }
                    .keyboardType(kind.allowsDecimal ? .decimalPad : .numberPad)
                    .multilineTextAlignment(.trailing)
                    .focused(focus)
                    .accessibilityLabel("\(kind.title) \(kind.suffix)")
                Text(kind.suffix).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            if let error { Label(error, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.red) }
        }
    }
}

private struct SyncProgressView: View {
    let progress: SyncProgress
    let steps: Int
    let stop: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if progress.total > 0 {
                ProgressView(value: Double(progress.completed), total: Double(progress.total)) {
                    Text("\(title) \(progress.completed.formatted()) / \(progress.total.formatted())").monospacedDigit()
                }
            } else {
                ProgressView { Text(title) }
            }
            Button("중단", role: .cancel, action: stop).buttonStyle(.bordered)
        }
    }

    private var title: String {
        switch progress.phase {
        case .listings: "1/\(steps) 종목 목록"
        case .dividends: "2/\(steps) 배당"
        case .perShare: "3/\(steps) 실적"
        case .financials: "4/\(steps) DART 실적"
        case .done: "마무리"
        }
    }
}

struct StockResultRow: View {
    let row: ScreenRow

    var body: some View {
        HStack {
            NavigationLink { StockDetailView(row: row) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    ViewThatFits(in: .horizontal) {
                        HStack { Text(row.listing.name).font(.headline); Spacer(minLength: 8); yield }
                        VStack(alignment: .leading) { Text(row.listing.name).font(.headline); yield }
                    }
                    OneLineText([CriterionKind.roe, .per, .pbr].map { "\($0.title) \(Formatting.metric(row.metrics.values[$0] ?? .unavailable, kind: $0))" }.joined(separator: "  "))
                        .foregroundStyle(.secondary).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
            WatchStar(code: row.id, name: row.listing.name)
        }
    }

    private var yield: some View {
        Text("배당 \(Formatting.metric(row.metrics.values[.dividendYield] ?? .unavailable, kind: .dividendYield))").monospacedDigit().foregroundStyle(.tint)
    }
}
