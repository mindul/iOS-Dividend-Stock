import SwiftUI

@main
struct DividendApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                Tab("배당", systemImage: "wonsign.circle") { Text("배당") }
            }
        }
    }
}
