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

struct MascotEmptyView<Actions: View>: View {
    let title: String
    let message: String
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 12) {
            Image(.puppy).resizable().scaledToFit().frame(width: 112).clipShape(.rect(cornerRadius: 28)).accessibilityHidden(true)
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

/// 목록에서 여러 종목을 골라 지우는 편집 상태.
struct ListEditing {
    var mode = EditMode.inactive
    var selection: Set<String> = []
    var isConfirming = false
    var isActive: Bool { mode.isEditing }
}

/// 편집, 전체 선택, 삭제, 완료 버튼과 삭제 확인 창.
struct EditableList: ViewModifier {
    @Binding var editing: ListEditing
    let title: String
    let codes: Set<String>
    let question: String
    let warning: String
    let addTitle: String
    let add: () -> Void
    let delete: (Set<String>) async throws -> Void
    @State private var error: String?

    /// 편집하는 동안 목록에서 사라진 종목은 뺀다.
    private var selected: Set<String> { editing.selection.intersection(codes) }

    func body(content: Content) -> some View {
        content
            .environment(\.editMode, $editing.mode)
            .navigationTitle(editing.isActive ? (selected.isEmpty ? "종목 선택" : "\(selected.count)개 선택") : title)
            .toolbar { toolbar }
            .onChange(of: codes.isEmpty) { _, isEmpty in if isEmpty { finish() } }
            .errorAlert($error)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        if editing.isActive {
            ToolbarItem(placement: .topBarLeading) {
                let isAll = selected == codes
                Button(isAll ? "전체 해제" : "전체 선택") { editing.selection = isAll ? [] : codes }
            }
            // 도구 막대에 따로 넣으면 버튼이 양 끝으로 밀린다. 한 묶음으로 두고 선 양쪽의 같은 너비 안에서 가운데에 놓는다.
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 0) {
                    Button(role: .destructive) { editing.isConfirming = true } label: {
                        Image(systemName: "trash").frame(width: 56, height: 44).contentShape(.rect)
                    }
                    .accessibilityLabel("삭제")
                    .disabled(selected.isEmpty)
                    .confirmationDialog(question, isPresented: $editing.isConfirming, titleVisibility: .visible) {
                        Button("\(selected.count)개 삭제", role: .destructive, action: deleteSelected)
                    } message: {
                        Text(warning)
                    }
                    Rectangle().fill(.secondary).frame(width: 1, height: 22).accessibilityHidden(true)
                    Button(action: finish) { Text("완료").frame(width: 56, height: 44).contentShape(.rect) }
                }
                .buttonStyle(.plain)
            }
        } else {
            if !codes.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Button("편집") {
                        editing.selection = []
                        withAnimation { editing.mode = .active }
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) { Button(addTitle, systemImage: "plus", action: add) }
        }
    }

    private func finish() {
        editing.selection = []
        withAnimation { editing.mode = .inactive }
    }

    private func deleteSelected() {
        let codes = selected
        Task {
            do {
                try await delete(codes)
                finish()
            } catch { self.error = ErrorText.describe(error) }
        }
    }
}

/// 편집 중의 링크는 비활성 상태로 흐려지므로 내용만 보여준다.
struct EditableLink<Destination: View, Label: View>: View {
    let isEditing: Bool
    @ViewBuilder let destination: () -> Destination
    @ViewBuilder let label: () -> Label

    var body: some View {
        if isEditing { label() } else { NavigationLink(destination: destination, label: label) }
    }
}

/// 자리가 모자라면 글씨를 필요한 만큼만 줄여 한 줄로 보여준다. 손쉬운 사용의 큰 글자에서는 줄이지 않고 줄을 바꾼다.
struct OneLineText: View {
    @Environment(\.dynamicTypeSize) private var size
    private let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.subheadline)
            .lineLimit(size.isAccessibilitySize ? nil : 1)
            .minimumScaleFactor(size.isAccessibilitySize ? 1 : 0.6)
    }
}

/// 입력하는 동안 세 자리마다 쉼표를 넣는 숫자 입력칸.
/// SwiftUI의 TextField는 입력 중에 값을 고치면 빠르게 누른 숫자가 사라져서, 글자가 들어오는 순간 처리하는 UITextField를 쓴다.
struct GroupedNumberField: UIViewRepresentable {
    private let placeholder: String
    private let label: String
    private let keyboard: UIKeyboardType
    @Binding private var text: String

    init(_ placeholder: String, text: Binding<String>, label: String, keyboard: UIKeyboardType = .numberPad) {
        self.placeholder = placeholder
        self.label = label
        self.keyboard = keyboard
        _text = text
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.delegate = context.coordinator
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.textAlignment = .right
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // SwiftUI의 키보드 도구 막대는 UITextField에 나오지 않는다.
        let bar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        bar.items = [.flexibleSpace(), UIBarButtonItem(title: "완료", primaryAction: UIAction(title: "완료") { [weak field] _ in field?.resignFirstResponder() })]
        bar.sizeToFit()
        field.inputAccessoryView = bar
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.text = $text
        field.placeholder = placeholder
        field.accessibilityLabel = label
        field.keyboardType = keyboard
        let grouped = NumberInput.grouped(text)
        if field.text != grouped { field.text = grouped }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextField, context: Context) -> CGSize? {
        let ideal = uiView.intrinsicContentSize
        guard let width = proposal.width, width.isFinite else { return ideal }
        return CGSize(width: max(width, 0), height: ideal.height)
    }

    @MainActor final class Coordinator: NSObject, UITextFieldDelegate {
        var text: Binding<String>

        init(text: Binding<String>) { self.text = text }

        func textField(_ field: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String) -> Bool {
            let old = (field.text ?? "") as NSString
            var range = range
            // 쉼표만 지우면 다시 생기므로 그 앞의 숫자를 지운다.
            if string.isEmpty, range.location > 0, old.substring(with: range) == "," {
                range = NSRange(location: range.location - 1, length: 2)
            }
            var trailing = old.substring(from: range.location + range.length).count { $0 != "," }
            let new = NumberInput.grouped(old.replacingCharacters(in: range, with: string))
            field.text = new
            text.wrappedValue = new
            // 커서 뒤에 있던 숫자의 개수를 지켜 커서 자리를 맞춘다.
            var offset = 0
            for character in new.reversed() where trailing > 0 {
                offset -= 1
                if character != "," { trailing -= 1 }
            }
            if let position = field.position(from: field.endOfDocument, offset: offset) {
                field.selectedTextRange = field.textRange(from: position, to: position)
            }
            return false
        }
    }
}

/// GroupedNumberField는 FocusState를 따르지 않으므로 키보드를 직접 내린다.
@MainActor func dismissKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}

/// 네이버증권의 종목 페이지를 기본 브라우저로 연다.
struct NaverLink: View {
    let listing: StockListing
    var body: some View { Link(destination: listing.naverURL) { Label("네이버증권으로 이동", systemImage: "safari") } }
}
