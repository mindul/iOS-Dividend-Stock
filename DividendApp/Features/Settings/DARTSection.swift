import DividendCore
import DividendStore
import SwiftUI

struct DARTSection: View {
    @Environment(AppModel.self) private var app
    var focus: FocusState<Bool>.Binding
    @State private var key = ""
    @State private var isChecking = false
    @State private var error: String?
    @State private var asksRemoval = false

    var body: some View {
        Section {
            if app.hasDARTKey { Label("DART 연결됨", systemImage: "checkmark.circle.fill").foregroundStyle(.tint) }
            SecureField("DART 인증키", text: $key).focused(focus)
            Button(action: save) {
                HStack { Text(app.hasDARTKey ? "DART 키 바꾸기" : "DART 연결"); if isChecking { Spacer(); ProgressView() } }
            }
            .disabled(isChecking || DARTKeyVault.normalized(key) == nil)
            if let error { Label(error, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(.red) }
            if app.hasDARTKey {
                Button("DART 키 지우기", role: .destructive) { asksRemoval = true }
                    .confirmationDialog("저장된 DART 키를 지웁니다. 받은 실적은 그대로 남습니다.", isPresented: $asksRemoval, titleVisibility: .visible) {
                        Button("DART 키 지우기", role: .destructive) { do { try app.clearDARTKey() } catch { self.error = "키를 지우지 못했습니다." } }
                    }
            }
        } header: {
            Text("금융감독원 DART")
        } footer: {
            Text("ROE·PER·PBR을 최근 분기 실적으로 계산합니다. 연결한 뒤 추천 탭에서 조회하고 \"이어서 받기\"를 누르세요. 키는 이 iPhone의 Keychain에만 저장합니다.")
        }
    }

    private func save() {
        focus.wrappedValue = false
        isChecking = true
        error = nil
        Task {
            defer { isChecking = false }
            do {
                try await app.saveDARTKey(key)
                key = ""
            } catch { self.error = ErrorText.describe(error) }
        }
    }
}
