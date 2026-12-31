import SwiftUI

struct HomeScreen: View {
    @Environment(AppContainer.self) private var container
    @State private var viewModel: HomeViewModel?
    let onSelectItem: (TMDBMediaItem) -> Void

    var body: some View {
        Group {
            if let vm = viewModel {
                content(vm: vm)
            } else {
                ProgressView("Načítavam katalóg…")
                    .tint(.white)
            }
        }
        .task {
            if viewModel == nil {
                let vm = HomeViewModel(
                    tmdb: container.tmdbService,
                    prehrajTo: container.prehrajToService,
                    persistence: container.persistence
                )
                viewModel = vm
                await vm.loadInitialIfNeeded()
            }
        }
    }

    @ViewBuilder
    private func content(vm: HomeViewModel) -> some View {
        if vm.isLoading && vm.trending.isEmpty {
            loadingSkeleton
        } else if let error = vm.errorMessage, vm.trending.isEmpty {
            VStack {
                Spacer()
                SlovakRetryStateView(
                    title: "Nepodarilo sa načítať katalóg",
                    message: error
                ) {
                    Task { await vm.reloadAll() }
                }
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 52) {
                    if let hero = vm.heroItem {
                        heroBanner(hero: hero, vm: vm)
                    }

                    if !vm.continueWatching.isEmpty {
                        VStack(alignment: .leading, spacing: 22) {
                            sectionHeader("Pokračovať v pozeraní")
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 32) {
                                    ForEach(vm.continueWatching) { record in
                                        ContinueWatchingCardView(
                                            record: record,
                                            onFocusColor: { container.updateAmbientColor($0) }
                                        ) {
                                            onSelectItem(record.toMediaItem())
                                        }
                                    }
                                }
                                .padding(.horizontal, TVDesign.horizontalSafeMargin)
                                .padding(.vertical, 20)
                            }
                        }
                    }

                    mediaCarousel(
                        title: "Trending teraz",
                        items: vm.trending,
                        onAppearItem: { item in
                            Task { await vm.loadMoreTrendingIfNeeded(currentItem: item) }
                        }
                    )

                    mediaCarousel(
                        title: "Novinky v kinách",
                        items: vm.nowPlayingMovies,
                        onAppearItem: { item in
                            Task { await vm.loadMoreNowPlayingIfNeeded(currentItem: item) }
                        }
                    )

                    mediaCarousel(
                        title: "Najlepšie hodnotené filmy",
                        items: vm.topRatedMovies,
                        onAppearItem: { item in
                            Task { await vm.loadMoreTopRatedIfNeeded(currentItem: item) }
                        }
                    )

                    mediaCarousel(
                        title: "Populárne seriály",
                        items: vm.popularSeries,
                        onAppearItem: { item in
                            Task { await vm.loadMoreSeriesIfNeeded(currentItem: item) }
                        }
                    )
                }
                .padding(.bottom, TVDesign.verticalSafeMargin + 40)
            }
            .ignoresSafeArea(edges: .top)
        }
    }

    private func heroBanner(hero: TMDBDetail, vm: HomeViewModel) -> some View {
        ZStack(alignment: .bottomLeading) {
            AsyncCachedImage(
                url: hero.backdropURL,
                onDominantColor: { container.updateAmbientColor($0) }
            ) {
                ShimmerPlaceholder(cornerRadius: 0)
            }
            .frame(height: 820)
            .frame(maxWidth: .infinity)
            .clipped()

            // Cinematic bottom & side gradients fading seamlessly into obsidian #050508
            LinearGradient(
                colors: [
                    Color.black.opacity(0.38),
                    Color.clear,
                    TVDesign.obsidianBase.opacity(0.82),
                    TVDesign.obsidianBase
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            LinearGradient(
                colors: [TVDesign.obsidianBase.opacity(0.92), Color.clear],
                startPoint: .leading,
                endPoint: .center
            )

            VStack(alignment: .leading, spacing: 20) {
                if let logoURL = hero.preferredLogoURL {
                    AsyncCachedImage(url: logoURL, contentMode: .fit) {
                        Text(hero.displayTitle)
                            .font(.system(size: 64, weight: .heavy))
                            .foregroundStyle(.white)
                    }
                    .frame(maxWidth: 560, maxHeight: 140, alignment: .leading)
                } else {
                    Text(hero.displayTitle)
                        .font(.system(size: 64, weight: .heavy))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .frame(maxWidth: 860, alignment: .leading)
                }

                // Metadata strip
                HStack(spacing: 16) {
                    HStack(spacing: 6) {
                        Image(systemName: "star.fill")
                            .foregroundStyle(TVDesign.vipGold)
                        Text(hero.formattedRating)
                            .fontWeight(.bold)
                    }
                    if let year = hero.releaseYear {
                        Text("• \(String(year))")
                    }
                    if let runtime = hero.formattedRuntime {
                        Text("• \(runtime)")
                    }
                    if let genres = hero.genres, !genres.isEmpty {
                        Text("• " + genres.prefix(3).map(\.name).joined(separator: ", "))
                    }
                }
                .font(.system(size: 23, weight: .medium))
                .foregroundStyle(.white.opacity(0.86))

                if let overview = hero.overview, !overview.isEmpty {
                    Text(overview)
                        .font(.system(size: 24))
                        .foregroundStyle(.white.opacity(0.78))
                        .lineLimit(3)
                        .frame(maxWidth: 820, alignment: .leading)
                }

                if let err = vm.errorMessage {
                    Text(err)
                        .font(.system(size: 20, weight: .medium))
                        .foregroundStyle(.red.opacity(0.9))
                }

                HStack(spacing: 22) {
                    Button {
                        Task {
                            if let launch = await vm.quickPlayHero() {
                                container.launchPlayer(launch)
                            }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            if vm.isResolvingQuickPlay {
                                ProgressView().tint(.black)
                            } else {
                                Image(systemName: "play.fill")
                            }
                            Text("Prehrať teraz")
                        }
                    }
                    .buttonStyle(GlassActionButtonStyle(isPrimary: true))

                    Button {
                        onSelectItem(hero.toMediaItem())
                    } label: {
                        Label("Viac info / Zdroje", systemImage: "info.circle")
                    }
                    .buttonStyle(GlassActionButtonStyle(isPrimary: false))

                    let isSaved = container.persistence.isSaved(tmdbId: hero.id, mediaType: hero.mediaType)
                    Button {
                        container.persistence.toggleSaved(item: hero.toMediaItem())
                    } label: {
                        Label(
                            isSaved ? "V knižnici" : "+ Do knižnice",
                            systemImage: isSaved ? "checkmark" : "plus"
                        )
                    }
                    .buttonStyle(GlassActionButtonStyle(isPrimary: false))
                }
                .padding(.top, 8)
            }
            .padding(.horizontal, TVDesign.horizontalSafeMargin)
            .padding(.bottom, 54)
        }
        .frame(height: 820)
    }

    private func mediaCarousel(
        title: String,
        items: [TMDBMediaItem],
        onAppearItem: @escaping (TMDBMediaItem) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            sectionHeader(title)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 34) {
                    ForEach(items) { item in
                        MediaPosterCardView(
                            item: item,
                            onFocusColor: { container.updateAmbientColor($0) }
                        ) {
                            onSelectItem(item)
                        }
                        .onAppear {
                            onAppearItem(item)
                        }
                    }
                }
                .padding(.horizontal, TVDesign.horizontalSafeMargin)
                .padding(.vertical, 24)
            }
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 32, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, TVDesign.horizontalSafeMargin)
    }

    private var loadingSkeleton: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 44) {
                ShimmerPlaceholder(cornerRadius: 0)
                    .frame(height: 700)

                ForEach(0..<3, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 18) {
                        ShimmerPlaceholder(cornerRadius: 8)
                            .frame(width: 280, height: 32)
                            .padding(.horizontal, TVDesign.horizontalSafeMargin)
                        HStack(spacing: 34) {
                            ForEach(0..<6, id: \.self) { _ in
                                ShimmerPlaceholder()
                                    .frame(width: 250, height: 375)
                            }
                        }
                        .padding(.horizontal, TVDesign.horizontalSafeMargin)
                    }
                }
            }
        }
        .ignoresSafeArea(edges: .top)
    }
}
