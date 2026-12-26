import DividendCore
import DividendStore
import SwiftUI

struct StockSearchView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let onSelect: (StockListing) -> Void
    @State private var text = ""
    @State private var results: [StockListing] = []
    @State private var isPreparing = true
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List(results, id: \.code) { listing in
                Button { onSelect(listing) } label: {
                    HStack {
                        Text(listing.name)
                        Spacer()
                        Text(listing.code).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
            .overlay {
                if isPreparing {
                    ProgressView("종목 목록을 받는 중")
                } else if let error, results.isEmpty {
                    ContentUnavailableView(error, systemImage: "wifi.exclamationmark")
                } else if results.isEmpty && !text.isEmpty {
                    ContentUnavailableView.search(text: text)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let error, !results.isEmpty { Label(error, systemImage: "exclamationmark.triangle").font(.footnote).padding().background(.bar) }
            }
            .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "종목명 또는 종목코드")
            .navigationTitle("종목 찾기")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } } }
            .task {
                do { try await app.prepareSearch() } catch { self.error = ErrorText.describe(error) }
                isPreparing = false
                await search()
            }
            .task(id: text) { await search() }
        }
    }

    private func search() async { results = (try? await app.store.search(text)) ?? [] }
}
