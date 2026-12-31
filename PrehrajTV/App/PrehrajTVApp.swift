import SwiftData
import SwiftUI

@main
struct PrehrajTVApp: App {
    @State private var container = AppContainer()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(container)
                .preferredColorScheme(.dark)
        }
    }
}
