import SwiftUI

struct CatalogScreen: View {
    @Environment(AppContainer.self) private var container
    let mediaType: MediaType
    let onSelectItem: (TMDBMediaItem) -> Void

    @State private var viewModel: CatalogViewModel?

    private let gridColumns = [
        GridItem(.adaptive(minimum: 250, maximum: 280), spacing: 36)
    ]

    var body: some View {
        Group {
            if let vm = viewModel {
                content(vm: vm)
            } else {
                ProgressView("Načítavam…").tint(.white)
            }
        }
        .task(id: mediaType) {
            if viewModel == nil || viewModel?.mediaType != mediaType {
                let vm = CatalogViewModel(mediaType: mediaType, tmdb: container.tmdbService)
                viewModel = vm
                await vm.loadInitialIfNeeded()
            }
        }
    }

    private func content(vm: CatalogViewModel) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 30) {
                // Header & Sort Pills
                HStack(alignment: .center) {
                    Text(mediaType == .movie ? "Filmy" : "Seriály")
                        .font(.system(size: 48, weight: .heavy))
                        .foregroundStyle(.white)

                    Spacer()

                    HStack(spacing: 14) {
                        ForEach(vm.availableSortOptions) { option in
                            filterPill(
                                title: option.slovakTitle,
                                isSelected: vm.selectedSort == option
                            ) {
                                Task { await vm.selectSort(option) }
                            }
                        }
                    }
                }
                .padding(.horizontal, TVDesign.horizontalSafeMargin)

                // Genre filter pills
                if !vm.genres.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            filterPill(title: "Všetky žánre", isSelected: vm.selectedGenreId == nil) {
                                Task { await vm.selectGenre(nil) }
                            }
                            ForEach(vm.genres) { genre in
                                filterPill(title: genre.name, isSelected: vm.selectedGenreId == genre.id) {
                                    Task { await vm.selectGenre(genre.id) }
                                }
                            }
                        }
                        .padding(.horizontal, TVDesign.horizontalSafeMargin)
                        .padding(.vertical, 8)
                    }
                }

                // Grid content
                if vm.isLoading && vm.items.isEmpty {
                    LazyVGrid(columns: gridColumns, spacing: 44) {
                        ForEach(0..<12, id: \.self) { _ in
                            ShimmerPlaceholder()
                                .frame(width: 250, height: 375)
                        }
                    }
                    .padding(.horizontal, TVDesign.horizontalSafeMargin)
                } else if let error = vm.errorMessage, vm.items.isEmpty {
                    SlovakRetryStateView(
                        title: "Nepodarilo sa načítať zoznam",
                        message: error
                    ) {
                        Task { await vm.reloadGrid() }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 80)
                } else {
                    LazyVGrid(columns: gridColumns, spacing: 44) {
                        ForEach(vm.items) { item in
                            MediaPosterCardView(
                                item: item,
                                onFocusColor: { container.updateAmbientColor($0) }
                            ) {
                                onSelectItem(item)
                            }
                            .onAppear {
                                Task { await vm.loadNextPageIfNeeded(currentItem: item) }
                            }
                        }
                    }
                    .padding(.horizontal, TVDesign.horizontalSafeMargin)
                    .padding(.top, 10)

                    if vm.isLoadingNextPage {
                        HStack {
                            Spacer()
                            ProgressView("Načítavam ďalšie tituly…")
                                .tint(.white)
                                .padding(.vertical, 32)
                            Spacer()
                        }
                    }
                }
            }
            .padding(.top, 130)
            .padding(.bottom, TVDesign.verticalSafeMargin + 40)
        }
    }

    private func filterPill(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 21, weight: isSelected ? .bold : .medium))
                .foregroundStyle(isSelected ? Color.black : Color.white)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(
                    Capsule(style: .continuous)
                        .fill(isSelected ? Color.white : Color.white.opacity(0.10))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(TVDesign.specularBorder, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}
