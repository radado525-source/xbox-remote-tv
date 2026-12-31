import SwiftUI
import UIKit

@main
struct XboxRemoteTVApp: App {
    @StateObject private var viewModel = AppViewModel()

    var body: some Scene {
        WindowGroup {
            RootView(viewModel: viewModel)
                .preferredColorScheme(.dark)
                .onChange(of: viewModel.isPresentingStreamScreen) { _, isStreaming in
                    UIApplication.shared.isIdleTimerDisabled = isStreaming
                }
        }
    }
}
