import DividendCore
import DividendStore
import SwiftUI

extension Color {
    /// 흰 글씨를 올리는 버튼 배경. 다크 모드의 강조색은 너무 밝아 따로 둔다.
    static let buttonFill = Color(red: 0.09, green: 0.44, blue: 0.31)

    /// 국내 관례에 따라 오름은 빨강, 내림은 파랑.
    static func change(_ value: Decimal) -> Color { value > 0 ? .red : value < 0 ? .blue : .secondary }
}

/// 갱신 오류나 키 안내를 목록 맨 위에 보여준다.
struct StatusSection: View {
    @Environment(AppModel.self) private var app
    @Environment(\.selectedTab) private var selectedTab

    var body: some View {
        if !app.hasCredentials {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label("한국투자증권 API 키가 필요합니다", systemImage: "key").font(.headline)
                    Text("시세와 배당 일정을 받으려면 설정에서 키를 한 번 입력하세요.").font(.subheadline).foregroundStyle(.secondary)
                    Button("설정 열기") { selectedTab.wrappedValue = .settings }.buttonStyle(.bordered)
                }
            }
        } else if let message = app.message {
            Section { Label(message, systemImage: "exclamationmark.triangle").font(.subheadline) }
        }
    }
}

struct SquirrelEmptyView<Actions: View>: View {
    let title: String
    let message: String
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 12) {
            Image(.squirrel).resizable().scaledToFit().frame(width: 112).clipShape(.rect(cornerRadius: 28)).accessibilityHidden(true)
            Text(title).font(.headline)
            Text(message).font(.subheadline).foregroundStyle(.secondary)
            actions
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}

/// 이름과 값을 나란히 놓고, 글자가 커지면 위아래로 놓는다.
struct ValueRow: View {
    let title: String
    let value: String
    var color: Color = .primary

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack { Text(title).foregroundStyle(.secondary); Spacer(minLength: 12); Text(value).foregroundStyle(color) }
            VStack(alignment: .leading) { Text(title).foregroundStyle(.secondary); Text(value).foregroundStyle(color) }
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }
}

struct WatchStar: View {
    @Environment(AppModel.self) private var app
    let code: String
    let name: String
    @State private var asksRemoval = false
    @State private var error: String?

    private var isWatched: Bool { app.watchCodes.contains(code) }

    var body: some View {
        Button {
            let entry = app.watch.first { $0.id == code }?.entry
            if let entry, !entry.memo.isEmpty || entry.targetPrice != nil { asksRemoval = true } else { toggle() }
        } label: {
            Image(systemName: isWatched ? "star.fill" : "star").imageScale(.large).frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(isWatched ? "\(name) 관심종목 해제" : "\(name) 관심종목 등록")
        .confirmationDialog("메모와 목표 매수가도 함께 지워집니다.", isPresented: $asksRemoval, titleVisibility: .visible) {
            Button("관심종목 해제", role: .destructive, action: toggle)
        }
        .errorAlert($error)
    }

    private func toggle() {
        Task {
            do { try await app.toggleWatch(code: code) } catch { self.error = ErrorText.describe(error) }
            if isWatched { await app.refresh(force: false) }
        }
    }
}

extension View {
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert("변경하지 못했습니다", isPresented: Binding(get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } })) {
            Button("확인") {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }

    /// 숫자 키패드에는 완료 키가 없어 직접 둔다.
    func keyboardDoneButton(_ focus: FocusState<Bool>.Binding) -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("완료") { focus.wrappedValue = false }
            }
        }
    }
}

extension DayDate {
    static let timeZone = TimeZone(identifier: "Asia/Seoul")!
}
