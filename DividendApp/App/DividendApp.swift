import DividendStore
import SwiftUI

@main
struct DividendApp: App {
    @State private var services = Result { try AppServices.make() }

    var body: some Scene {
        WindowGroup {
            switch services {
            case .success(let services):
                RootView().environment(services.app).environment(services.recommend)
            case .failure:
                ContentUnavailableView(
                    "저장된 데이터를 열지 못했습니다", systemImage: "externaldrive.badge.exclamationmark",
                    description: Text("기록은 지우지 않았습니다. 앱을 완전히 닫았다가 다시 열어 보세요."))
            }
        }
    }
}
