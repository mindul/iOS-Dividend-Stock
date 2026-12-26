import DividendStore
import SwiftUI

enum AppTab: String, Hashable { case dividend, holdings, recommend, watch, settings }

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = AppTab.initial
    @State private var scheduling = LatestTask()

    var body: some View {
        TabView(selection: $tab) {
            Tab("배당", systemImage: "wonsign.circle", value: .dividend) { DividendView() }
            Tab("보유", systemImage: "briefcase", value: .holdings) { HoldingsView() }
            Tab("관심", systemImage: "star", value: .watch) { WatchView() }
            Tab("추천", systemImage: "line.3.horizontal.decrease.circle", value: .recommend) { RecommendView() }
            Tab("설정", systemImage: "gearshape", value: .settings) { SettingsView() }
        }
        .environment(\.selectedTab, $tab)
        .environment(\.locale, Locale(identifier: "ko_KR"))
        #if DEBUG
        .preferredColorScheme(UserDefaults.standard.bool(forKey: "dark") ? .dark : nil)
        #endif
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { Task { await app.refresh(force: false) } }
        }
        .onChange(of: app.plannedNotifications) { _, planned in
            scheduling.run { await NotificationService.reschedule(planned) }
        }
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
