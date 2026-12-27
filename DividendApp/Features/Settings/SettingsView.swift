import DividendCore
import DividendStore
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var tax = ""
    @State private var notificationDenied = false
    @FocusState private var isFocused: Bool

    var body: some View {
        @Bindable var app = app
        NavigationStack {
            Form {
                CredentialSection(focus: $isFocused)
                DARTSection(focus: $isFocused)
                Section {
                    LabeledContent("배당소득세율") {
                        HStack {
                            TextField("15.4", text: $tax).keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused($isFocused)
                            Text("%")
                        }
                    }
                } header: {
                    Text("세금")
                } footer: {
                    Text(isTaxValid ? "일반 계좌는 15.4%입니다. 실제 입금액과 몇 원 다를 수 있습니다." : "0에서 100 사이의 숫자를 입력하세요.")
                }
                Section {
                    Toggle("배당 일정 알림", isOn: Binding(get: { app.notificationsEnabled }, set: setNotifications))
                } footer: {
                    Text(notificationDenied
                        ? "iPhone 설정에서 배당강아지의 알림을 허용해 주세요."
                        : "금액이 발표된 배당의 마지막 매수일 3일 전과 당일, 지급일 오전 9시에 알려드립니다. 앱을 다시 설치해야 할 때도 전날 오전 9시에 알려드립니다. 새 일정은 앱을 열 때 반영됩니다.")
                }
                BackupSection()
            }
            .navigationTitle("설정")
            .keyboardDoneButton($isFocused)
            .onAppear { tax = "\(app.taxPercent)" }
            .onChange(of: app.taxPercent) { _, value in if !isFocused { tax = "\(value)" } }
            .onChange(of: tax) {
                guard isTaxValid, let value = NumberInput.decimal(tax), value != app.taxPercent else { return }
                app.taxPercent = value
                Task { await app.reload() }
            }
        }
    }

    private var isTaxValid: Bool { NumberInput.decimal(tax).map { $0 <= 100 } ?? false }

    private func setNotifications(_ isOn: Bool) {
        guard isOn else { app.notificationsEnabled = false; return }
        Task {
            let allowed = await NotificationService.requestPermission()
            app.notificationsEnabled = allowed
            notificationDenied = !allowed
        }
    }
}

private struct CredentialSection: View {
    @Environment(AppModel.self) private var app
    var focus: FocusState<Bool>.Binding
    @State private var appKey = ""
    @State private var appSecret = ""
    @State private var isChecking = false
    @State private var error: String?
    @State private var asksRemoval = false

    var body: some View {
        Section {
            if app.hasCredentials { Label("연결됨", systemImage: "checkmark.circle.fill").foregroundStyle(.tint) }
            TextField("App Key", text: $appKey).textInputAutocapitalization(.never).autocorrectionDisabled().focused(focus)
            SecureField("App Secret", text: $appSecret).focused(focus)
            Button(action: save) {
                HStack { Text(app.hasCredentials ? "키 바꾸기" : "연결"); if isChecking { Spacer(); ProgressView() } }
            }
            .disabled(isChecking || KISCredentials(appKey: appKey, appSecret: appSecret) == nil)
            if let error { Label(error, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(.red) }
            if app.hasCredentials {
                Button("키 지우기", role: .destructive) { asksRemoval = true }
                    .confirmationDialog("저장된 키를 지웁니다. 거래 기록은 그대로 남습니다.", isPresented: $asksRemoval, titleVisibility: .visible) {
                        Button("키 지우기", role: .destructive) { do { try app.clearCredentials() } catch { self.error = "키를 지우지 못했습니다." } }
                    }
            }
        } header: {
            Text("한국투자증권 API")
        } footer: {
            Text("시세와 배당 일정 조회에만 씁니다. 키는 이 iPhone의 Keychain에만 저장하고 다시 보여주지 않습니다.")
        }
    }

    private func save() {
        focus.wrappedValue = false
        isChecking = true
        error = nil
        Task {
            defer { isChecking = false }
            do {
                try await app.saveCredentials(appKey: appKey, appSecret: appSecret)
                appKey = ""
                appSecret = ""
                await app.refresh(force: true)
            } catch { self.error = ErrorText.describe(error) }
        }
    }
}
