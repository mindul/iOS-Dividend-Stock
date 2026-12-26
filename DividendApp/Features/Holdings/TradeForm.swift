import DividendCore
import DividendStore
import SwiftUI

struct TradeForm: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let listing: StockListing
    let editing: TradeEntry?
    @State private var side: TradeSide
    @State private var date: Date
    @State private var quantity: String
    @State private var price: String
    @State private var memo: String
    @State private var error: String?
    @State private var isSaving = false
    @FocusState private var isFocused: Bool

    init(listing: StockListing, editing: TradeEntry?) {
        self.listing = listing
        self.editing = editing
        _side = State(initialValue: editing?.side ?? .buy)
        _date = State(initialValue: editing?.date.date(hour: 12) ?? Date())
        _quantity = State(initialValue: editing.map { "\($0.quantity)" } ?? "")
        _price = State(initialValue: editing.map { "\($0.price)" } ?? "")
        _memo = State(initialValue: editing?.memo ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("구분", selection: $side) {
                    Text("매수").tag(TradeSide.buy)
                    Text("매도").tag(TradeSide.sell)
                }
                .pickerStyle(.segmented)
                Section {
                    DatePicker("체결일", selection: $date, in: ...Date(), displayedComponents: .date)
                        .environment(\.timeZone, DayDate.timeZone)
                    LabeledContent("수량") { GroupedNumberField("0", text: $quantity, label: "수량").focused($isFocused) }
                    LabeledContent("단가") { GroupedNumberField("0", text: $price, label: "단가", keyboard: .decimalPad).focused($isFocused) }
                }
                .multilineTextAlignment(.trailing)
                Section("메모") { TextField("증권사, 계좌 등 (선택)", text: $memo).focused($isFocused) }
            }
            .navigationTitle(listing.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("저장", action: save).disabled(entry == nil || isSaving) }
            }
            .keyboardDoneButton($isFocused)
            .errorAlert($error)
        }
    }

    private var entry: TradeEntry? {
        guard let quantity = NumberInput.quantity(quantity), let price = NumberInput.decimal(price) else { return nil }
        let memo = memo.trimmingCharacters(in: .whitespacesAndNewlines)
        return TradeEntry(
            id: editing?.id ?? UUID(), code: listing.code, side: side, date: .today(now: date), quantity: quantity, price: price,
            memo: memo.isEmpty ? nil : memo)
    }

    private func save() {
        guard let entry else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await app.saveTrade(entry)
                dismiss()
                await app.refresh(force: false)
            } catch {
                self.error = ErrorText.describe(error)
            }
        }
    }
}
