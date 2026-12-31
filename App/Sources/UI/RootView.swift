import SwiftUI
import XboxRemoteCore

struct RootView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        ZStack {
            XboxTheme.backgroundGradient
                .ignoresSafeArea()

            if viewModel.isCheckingSavedSession {
                VStack(spacing: 28) {
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: 84, weight: .bold))
                        .foregroundStyle(XboxTheme.xboxNeonGreen)
                    Text("Xbox Remote TV")
                        .font(.system(size: 46, weight: .heavy, design: .rounded))
                    ProgressView("Restoring secure Xbox session…")
                        .font(.title3)
                }
            } else if viewModel.isSignedIn {
                TabView {
                    DashboardView(viewModel: viewModel)
                        .tabItem {
                            Label("Home", systemImage: "xbox.logo")
                        }

                    QualitySettingsView(viewModel: viewModel)
                        .tabItem {
                            Label("Quality", systemImage: "slider.horizontal.3")
                        }

                    NetworkDiagnosticsView(viewModel: viewModel)
                        .tabItem {
                            Label("Diagnostics", systemImage: "waveform.path.ecg")
                        }

                    AccountSettingsView(viewModel: viewModel)
                        .tabItem {
                            Label("Settings", systemImage: "gearshape.fill")
                        }
                }
            } else {
                AuthSignInView(viewModel: viewModel)
            }
        }
        .task {
            await viewModel.bootstrapOnAppear()
        }
        .fullScreenCover(isPresented: $viewModel.isPresentingStreamScreen) {
            ActiveStreamScreen(viewModel: viewModel)
        }
    }
}
