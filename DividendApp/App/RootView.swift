import DividendCore
import DividendStore
import SwiftUI

enum AppTab: String, Hashable { case dividend, holdings, recommend, watch, settings }

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = AppTab.initial
    @State private var scheduling = LatestTask()
    @State private var expiry: InstallExpiry?
    /// 앱을 열어 둔 채로는 하루에 한 번만 알린다. 새로 실행하면 다시 알린다.
    @State private var remindedDay: DayDate?
    @State private var welcoming = WelcomeView.launchDuration > 0

    var body: some View {
        TabView(selection: $tab) {
            Tab("배당", systemImage: "wonsign.circle", value: .dividend) { DividendView() }
            Tab("보유", systemImage: "briefcase", value: .holdings) { HoldingsView() }
            Tab("관심", systemImage: "star", value: .watch) { WatchView() }
            Tab("추천", systemImage: "line.3.horizontal.decrease.circle", value: .recommend) { RecommendView() }
            Tab("설정", systemImage: "gearshape", value: .settings) { SettingsView() }
        }
        .accessibilityHidden(welcoming)
        .overlay {
            if welcoming {
                WelcomeView(duration: WelcomeView.launchDuration) {
                    withAnimation(.easeInOut(duration: 0.3)) { welcoming = false }
                }
                .transition(.opacity)
            }
        }
        .environment(\.selectedTab, $tab)
        .environment(\.locale, Locale(identifier: "ko_KR"))
        #if DEBUG
        .preferredColorScheme(UserDefaults.standard.bool(forKey: "dark") ? .dark : nil)
        #endif
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            remindReinstall()
            Task { await app.refresh(force: false) }
        }
        .onChange(of: welcoming) { remindReinstall() }
        .onChange(of: app.plannedNotifications) { _, planned in
            scheduling.run { await NotificationService.reschedule(planned) }
        }
        .alert("곧 앱을 다시 설치해야 합니다", isPresented: Binding(get: { expiry != nil }, set: { if !$0 { expiry = nil } }), presenting: expiry) { _ in
            Button("확인") {}
        } message: {
            Text($0.message)
        }
    }

    private func remindReinstall() {
        // 환영 화면을 가리지 않도록 끝난 뒤에 알린다.
        guard !welcoming else { return }
        let today = DayDate.today()
        guard remindedDay != today, let installed = InstallExpiry.installed, installed.needsReinstall(now: Date()) else { return }
        remindedDay = today
        expiry = installed
    }
}

extension InstallExpiry {
    /// 시뮬레이터처럼 프로파일이 없으면 nil.
    static var installed: InstallExpiry? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-expiring") { return InstallExpiry(date: Date() + 3600) }
        #endif
        return Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
            .flatMap { try? Data(contentsOf: $0) }.flatMap(InstallExpiry.init(profile:))
    }
}

extension EnvironmentValues {
    @Entry var selectedTab: Binding<AppTab> = .constant(.dividend)
}

extension AppTab {
    static var initial: AppTab {
        #if DEBUG
        UserDefaults.standard.string(forKey: "tab").flatMap(AppTab.init) ?? .dividend
        #else
        .dividend
        #endif
    }
}
