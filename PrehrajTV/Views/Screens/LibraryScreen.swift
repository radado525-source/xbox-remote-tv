import SwiftUI

struct LibraryScreen: View {
    @Environment(AppContainer.self) private var container
    let onSelectItem: (TMDBMediaItem) -> Void

    @State private var viewModel: LibraryViewModel?

    private let gridColumns = [
        GridItem(.adaptive(minimum: 250, maximum: 280), spacing: 36)
    ]

    var body: some View {
        Group {
            if let vm = viewModel {
                content(vm: vm)
            } else {
                ProgressView().tint(.white)
            }
        }
        .onAppear {
            if viewModel == nil {
                viewModel = LibraryViewModel(persistence: container.persistence)
            }
            viewModel?.refresh()
        }
    }

    private func content(vm: LibraryViewModel) -> some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 34) {
                HStack {
                    Text("Moja knižnica")
                        .font(.system(size: 48, weight: .heavy))
                        .foregroundStyle(.white)

                    Spacer()

                    HStack(spacing: 14) {
                        ForEach(LibraryTab.allCases) { tab in
                            let selected = vm.selectedTab == tab
                            Button {
                                vm.selectedTab = tab
                            } label: {
                                Text(tab.rawValue)
                                    .font(.system(size: 22, weight: selected ? .bold : .medium))
                                    .foregroundStyle(selected ? .black : .white)
                                    .padding(.horizontal, 26)
                                    .padding(.vertical, 13)
                                    .background(
                                        Capsule().fill(selected ? Color.white : Color.white.opacity(0.1))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, TVDesign.horizontalSafeMargin)

                switch vm.selectedTab {
                case .saved:
                    if vm.savedItems.isEmpty {
                        emptyState(
                            icon: "bookmark",
                            title: "Zatiaľ nemáte uložené tituly",
                            subtitle: "Pridajte si filmy alebo seriály cez tlačidlo + Do knižnice."
                        )
                    } else {
                        LazyVGrid(columns: gridColumns, spacing: 44) {
                            ForEach(vm.savedItems) { record in
                                MediaPosterCardView(
                                    item: record.toMediaItem(),
                                    onFocusColor: { container.updateAmbientColor($0) }
                                ) {
                                    onSelectItem(record.toMediaItem())
                                }
                            }
                        }
                        .padding(.horizontal, TVDesign.horizontalSafeMargin)
                    }

                case .watching:
                    if vm.watchingItems.isEmpty {
                        emptyState(
                            icon: "play.circle",
                            title: "Žiadne rozpozerané tituly",
                            subtitle: "Váš postup prehrávania sa automaticky ukladá sem."
                        )
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 420, maximum: 480), spacing: 36)], spacing: 36) {
                            ForEach(vm.watchingItems) { record in
                                ContinueWatchingCardView(
                                    record: record,
                                    onFocusColor: { container.updateAmbientColor($0) }
                                ) {
                                    onSelectItem(record.toMediaItem())
                                }
                            }
                        }
                        .padding(.horizontal, TVDesign.horizontalSafeMargin)
                    }

                case .history:
                    if vm.historyItems.isEmpty {
                        emptyState(
                            icon: "clock",
                            title: "História pozerania je prázdna",
                            subtitle: "Všetky sledované filmy a epizódy sa zobrazia na tomto mieste."
                        )
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 420, maximum: 480), spacing: 36)], spacing: 36) {
                            ForEach(vm.historyItems) { record in
                                ContinueWatchingCardView(
                                    record: record,
                                    onFocusColor: { container.updateAmbientColor($0) }
                                ) {
                                    onSelectItem(record.toMediaItem())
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

    private func emptyState(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 18) {
            Image(systemName: icon)
                .font(.system(size: 62, weight: .light))
                .foregroundStyle(.white.opacity(0.45))
            Text(title)
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(.white)
            Text(subtitle)
                .font(.system(size: 22))
                .foregroundStyle(.white.opacity(0.65))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 120)
    }
}
