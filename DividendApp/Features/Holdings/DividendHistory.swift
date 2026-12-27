import DividendCore
import DividendStore
import SwiftUI

struct DividendHistorySection: View {
    @Environment(AppModel.self) private var app
    let listing: StockListing
    @State private var records: [DividendRecord] = []
    @State private var overridden: Set<DividendKey> = []
    @State private var editing: EditTarget?

    struct EditTarget: Identifiable { let id = UUID(); let record: DividendRecord }

    var body: some View {
        Section {
            if records.isEmpty { Text("배당 기록이 없습니다").foregroundStyle(.secondary) }
            ForEach(records, id: \.self) { record in
                Button { editing = EditTarget(record: record) } label: { label(record) }.buttonStyle(.plain)
            }
        } header: {
            Text("배당 이력")
        } footer: {
            if !records.isEmpty { Text("금액이 다르면 눌러서 고칠 수 있습니다. 액면분할 전 배당은 발표된 금액 그대로 입력하세요.") }
        }
        .task(id: app.isRefreshing) { await load() }
        .sheet(item: $editing, onDismiss: { Task { await load() } }) { target in
            OverrideForm(record: target.record, isOverridden: overridden.contains(target.record.key))
        }
    }

    private func label(_ record: DividendRecord) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(record.kind == .settlement ? "결산배당" : "중간배당").font(.headline)
                Spacer()
                Text(record.amount > 0 ? "주당 \(Formatting.won(record.amount))" : "금액 미정").monospacedDigit()
            }
            Text("기준일 \(Formatting.day(record.recordDate)) · " + (record.payDate.map { "지급일 \(Formatting.day($0))" } ?? "지급일 미정"))
                .font(.subheadline).foregroundStyle(.secondary)
            if record.adjusted(to: listing.faceValue).amount != record.amount {
                Text("지금 주식 기준 주당 \(Formatting.won(record.adjusted(to: listing.faceValue).amount))").font(.caption).foregroundStyle(.secondary)
            }
            if overridden.contains(record.key) { Label("직접 수정함", systemImage: "pencil").font(.caption).foregroundStyle(.secondary) }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func load() async {
        records = (try? await app.store.dividendRecords(code: listing.code)) ?? []
        overridden = (try? await app.store.overriddenKeys(code: listing.code)) ?? []
    }
}

private struct OverrideForm: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let record: DividendRecord
    let isOverridden: Bool
    @State private var amount: String
    @State private var hasPayDate: Bool
    @State private var payDate: Date
    @State private var error: String?
    @FocusState private var isFocused: Bool

    init(record: DividendRecord, isOverridden: Bool) {
        self.record = record
        self.isOverridden = isOverridden
        _amount = State(initialValue: record.amount > 0 ? "\(record.amount)" : "")
        _hasPayDate = State(initialValue: record.payDate != nil)
        _payDate = State(initialValue: (record.payDate ?? record.recordDate).date(hour: 12))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("기준일 \(Formatting.day(record.recordDate))") {
                    LabeledContent("주당 배당금") {
                        GroupedNumberField("0", text: $amount, label: "주당 배당금", keyboard: .decimalPad).focused($isFocused)
                    }
                    Toggle("지급일을 알고 있음", isOn: $hasPayDate)
                    if hasPayDate { DatePicker("지급일", selection: $payDate, displayedComponents: .date).environment(\.timeZone, DayDate.timeZone) }
                }
                if isOverridden { Button("받은 값으로 되돌리기", role: .destructive) { save(nil) } }
            }
            .navigationTitle("배당 수정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("저장") { save(value) }.disabled(value == nil) }
            }
            .keyboardDoneButton($isFocused)
            .errorAlert($error)
        }
    }

    private var value: Decimal? { NumberInput.decimal(amount).flatMap { $0 > 0 ? $0 : nil } }

    private func save(_ amount: Decimal?) {
        Task {
            do {
                try await app.setOverride(record, amount: amount, payDate: amount != nil && hasPayDate ? .today(now: payDate) : nil)
                dismiss()
            } catch { self.error = ErrorText.describe(error) }
        }
    }
}
