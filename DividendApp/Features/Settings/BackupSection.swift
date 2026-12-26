import DividendCore
import DividendStore
import SwiftUI
import UniformTypeIdentifiers

private struct BackupDocument: FileDocument {
    static let readableContentTypes = [UTType.json]
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct BackupSection: View {
    @Environment(AppModel.self) private var app
    @Environment(RecommendModel.self) private var recommend
    @State private var document: BackupDocument?
    @State private var fileName = ""
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var pending: Data?
    @State private var result: String?

    var body: some View {
        Section {
            Button("내보내기", systemImage: "square.and.arrow.up") {
                Task {
                    do {
                        document = BackupDocument(data: try await app.exportBackup())
                        fileName = BackupFile.fileName(at: Date())
                        isExporting = true
                    } catch { result = ErrorText.describe(error) }
                }
            }
            .fileExporter(isPresented: $isExporting, document: document, contentType: .json, defaultFilename: fileName) {
                switch $0 {
                case .success: result = "백업 파일을 저장했습니다."
                case .failure(let error): result = ErrorText.describeFile(error) ?? result
                }
            }
            Button("가져오기", systemImage: "square.and.arrow.down") { isImporting = true }
                .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json], onCompletion: read)
            if let previous = app.previousRecords {
                Button { pending = previous.data } label: {
                    Label {
                        VStack(alignment: .leading) {
                            Text("가져오기 전 기록으로 되돌리기")
                            Text("\(previous.savedAt.formatted(date: .abbreviated, time: .shortened)) 보관").font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: { Image(systemName: "arrow.uturn.backward") }
                }
            }
            if let result { Text(result).font(.subheadline) }
        } header: {
            Text("백업")
        } footer: {
            Text("거래, 관심종목, 조건이 저장됩니다. 앱을 지우면 기록도 사라지니 가끔 내보내 두세요. API 키는 포함하지 않습니다.")
        }
        .alert("현재 기록을 모두 바꿉니다", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { data in
            Button("바꾸기", role: .destructive) {
                Task {
                    do {
                        try await app.importBackup(data)
                        await recommend.criteriaReplaced()
                        result = "기록을 바꿨습니다."
                        await app.refresh(force: false)
                    } catch { result = ErrorText.describe(error) }
                }
            }
            Button("취소", role: .cancel) {}
        } message: { _ in
            Text("지금 저장된 거래, 관심종목, 조건이 선택한 백업 내용으로 바뀝니다. 지금 기록은 앱에 보관해 두므로 되돌릴 수 있습니다.")
        }
    }

    private func read(_ selection: Result<URL, any Error>) {
        let url: URL
        switch selection {
        case .success(let selected): url = selected
        case .failure(let error):
            result = ErrorText.describeFile(error) ?? result
            return
        }
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            try BackupFile.decode(data).validate()
            pending = data
        } catch { result = ErrorText.describeFile(error) }
    }
}
