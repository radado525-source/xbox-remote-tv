import SwiftUI

struct RootView: View {
    @Environment(AppContainer.self) private var container
    @State private var navigationStack: [TMDBMediaItem] = []

    var body: some View {
        @Bindable var bindableContainer = container

        ZStack(alignment: .top) {
            DynamicAmbientBackground(accentColor: container.ambientColor)

            if let activeDetail = navigationStack.last {
                DetailScreen(
                    item: activeDetail,
                    onSelectSimilar: { nextItem in
                        withAnimation(.easeInOut(duration: 0.25)) {
                            navigationStack.append(nextItem)
                        }
                    },
                    onDismiss: {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            _ = navigationStack.popLast()
                        }
                    }
                )
                .transition(.opacity)
            } else {
                activeTabContent
                    .transition(.opacity)

                // Floating Glassmorphic Pill Tab Bar (hidden during playback and detail screens)
                if container.activePlayerLaunch == nil {
                    GlassTabBar(
                        selectedTab: $bindableContainer.selectedTab,
                        isPremium: container.sessionManager.isPremium
                    )
                    .padding(.top, 28)
                    .zIndex(20)
                }
            }
        }
        .fullScreenCover(item: $bindableContainer.activePlayerLaunch) { launchContext in
            VideoPlayerScreen(
                context: launchContext,
                onDismiss: {
                    container.dismissPlayer()
                }
            )
            .environment(container)
        }
        .task {
            await container.bootstrap()
        }
    }

    @ViewBuilder
    private var activeTabContent: some View {
        switch container.selectedTab {
        case .home:
            HomeScreen(onSelectItem: pushDetail)
        case .movies:
            CatalogScreen(mediaType: .movie, onSelectItem: pushDetail)
        case .series:
            CatalogScreen(mediaType: .tv, onSelectItem: pushDetail)
        case .library:
            LibraryScreen(onSelectItem: pushDetail)
        case .search:
            SearchScreen(onSelectItem: pushDetail)
        case .settings:
            SettingsScreen()
        }
    }

    private func pushDetail(_ item: TMDBMediaItem) {
        withAnimation(.easeInOut(duration: 0.25)) {
            navigationStack.append(item)
        }
    }
}
