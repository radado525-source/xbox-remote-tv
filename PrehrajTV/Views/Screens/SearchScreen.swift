import SwiftUI

struct SearchScreen: View {
    @Environment(AppContainer.self) private var container
    let onSelectItem: (TMDBMediaItem) -> Void

    @State private var viewModel: SearchViewModel?

    private let gridColumns = [
        GridItem(.adaptive(minimum: 240, maximum: 270), spacing: 34)
    ]

    var body: some View {
        Group {
            if let vm = viewModel {
                content(vm: vm)
            } else {
                ProgressView().tint(.white)
            }
        }
        .task {
            if viewModel == nil {
                let vm = SearchViewModel(
                    tmdb: container.tmdbService,
                    prehrajTo: container.prehrajToService,
                    persistence: container.persistence
                )
                viewModel = vm
                await vm.loadQuickGenresIfNeeded()
            }
        }
    }

    private func content(vm: SearchViewModel) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 34) {
                // Search bar + Mode Switcher
                HStack(spacing: 24) {
                    HStack(spacing: 16) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 28))
                            .foregroundStyle(.white.opacity(0.65))
                        TextField(
                            vm.searchMode == .tmdb ? "Hľadať filmy a seriály (TMDB)…" : "Priame vyhľadávanie na Prehraj.to…",
                            text: Binding(
                                get: { vm.query },
                                set: { vm.query = $0 }
                            )
                        )
                        .font(.system(size: 28))
                    }
                    .padding(.horizontal, 26)
                    .padding(.vertical, 16)
                    .glassSurface(cornerRadius: 20)

                    HStack(spacing: 12) {
                        ForEach(SearchMode.allCases) { mode in
                            let selected = vm.searchMode == mode
                            Button {
                                vm.searchMode = mode
                            } label: {
                                Text(mode.rawValue)
                                    .font(.system(size: 21, weight: selected ? .bold : .medium))
                                    .foregroundStyle(selected ? .black : .white)
                                    .padding(.horizontal, 22)
                                    .padding(.vertical, 15)
                                    .background(
                                        Capsule().fill(selected ? Color.white : Color.white.opacity(0.1))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, TVDesign.horizontalSafeMargin)

                // Recent Searches & Quick Genre Chips when query is empty
                if vm.query.trimmingCharacters(in: .whitespacesAndNewlines).count < 2 {
                    if !vm.recentSearches.isEmpty {
                        VStack(alignment: .leading, spacing: 16) {
                            HStack {
                                Text("Nedávne vyhľadávania")
                                    .font(.system(size: 28, weight: .bold))
                                    .foregroundStyle(.white)
                                Spacer()
                                Button("Vymazať históriu") {
                                    vm.clearHistory()
                                }
                                .buttonStyle(GlassActionButtonStyle(isPrimary: false))
                            }
                            .padding(.horizontal, TVDesign.horizontalSafeMargin)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 14) {
                                    ForEach(vm.recentSearches, id: \.self) { recent in
                                        Button {
                                            vm.applyQuickQuery(recent)
                                        } label: {
                                            Label(recent, systemImage: "clock.arrow.circlepath")
                                                .font(.system(size: 21, weight: .medium))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 22)
                                                .padding(.vertical, 12)
                                                .glassSurface(cornerRadius: 30)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, TVDesign.horizontalSafeMargin)
                            }
                        }
                    }

                    if !vm.quickGenres.isEmpty {
                        VStack(alignment: .leading, spacing: 16) {
                            Text("Rýchle kategórie")
                                .font(.system(size: 28, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, TVDesign.horizontalSafeMargin)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 14) {
                                    ForEach(vm.quickGenres) { genre in
                                        Button {
                                            vm.applyQuickQuery(genre.name)
                                        } label: {
                                            Text(genre.name)
                                                .font(.system(size: 21, weight: .semibold))
                                                .foregroundStyle(.white)
                                                .padding(.horizontal, 24)
                                                .padding(.vertical, 13)
                                                .glassSurface(cornerRadius: 30)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, TVDesign.horizontalSafeMargin)
                            }
                        }
                    }
                } else if vm.isSearching {
                    HStack {
                        Spacer()
                        ProgressView("Vyhľadávam…")
                            .font(.system(size: 26))
                            .tint(.white)
                            .padding(.top, 80)
                        Spacer()
                    }
                } else if let err = vm.errorMessage {
                    Text(err)
                        .font(.system(size: 24))
                        .foregroundStyle(.red.opacity(0.9))
                        .padding(.horizontal, TVDesign.horizontalSafeMargin)
                } else if vm.searchMode == .tmdb {
                    if vm.tmdbResults.isEmpty {
                        emptyResultsView
                    } else {
                        LazyVGrid(columns: gridColumns, spacing: 40) {
                            ForEach(vm.tmdbResults) { item in
                                MediaPosterCardView(
                                    item: item,
                                    onFocusColor: { container.updateAmbientColor($0) }
                                ) {
                                    onSelectItem(item)
                                }
                            }
                        }
                        .padding(.horizontal, TVDesign.horizontalSafeMargin)
                    }
                } else {
                    if vm.directMirrors.isEmpty {
                        emptyResultsView
                    } else {
                        LazyVStack(spacing: 16) {
                            ForEach(vm.directMirrors) { mirror in
                                MirrorRowView(
                                    mirror: mirror,
                                    isResolving: vm.resolvingMirrorId == mirror.id
                                ) {
                                    Task {
                                        if let launch = await vm.resolveDirectMirror(mirror) {
                                            container.launchPlayer(launch)
                                        }
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, TVDesign.horizontalSafeMargin)
                    }
                }
            }
            .padding(.top, 130)
            .padding(.bottom, TVDesign.verticalSafeMargin + 40)
        }
    }

    private var emptyResultsView: some View {
        VStack(spacing: 16) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 56))
                .foregroundStyle(.white.opacity(0.4))
            Text("Žiadne výsledky")
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(.white)
            Text("Skúste iný názov alebo prepnite na priame Prehraj.to vyhľadávanie.")
                .font(.system(size: 22))
                .foregroundStyle(.white.opacity(0.65))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 90)
    }
}
