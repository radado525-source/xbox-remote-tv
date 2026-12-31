import SwiftUI

struct DetailScreen: View {
    @Environment(AppContainer.self) private var container
    let item: TMDBMediaItem
    let onSelectSimilar: (TMDBMediaItem) -> Void
    let onDismiss: () -> Void

    @State private var viewModel: DetailViewModel?
    @State private var showTrailerAlert = false

    var body: some View {
        ZStack {
            // Full-screen blurred TMDB backdrop
            AsyncCachedImage(
                url: viewModel?.detail?.backdropURL ?? item.originalBackdropURL,
                onDominantColor: { container.updateAmbientColor($0) }
            ) {
                TVDesign.obsidianBase
            }
            .ignoresSafeArea()
            .blur(radius: 26)
            .overlay(
                LinearGradient(
                    colors: [
                        TVDesign.obsidianBase.opacity(0.65),
                        TVDesign.obsidianBase.opacity(0.88),
                        TVDesign.obsidianBase
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
            )

            if let vm = viewModel {
                content(vm: vm)
            } else {
                ProgressView("Načítavam detail…")
                    .tint(.white)
            }
        }
        .task(id: item.id) {
            let vm = DetailViewModel(
                tmdbId: item.id,
                mediaType: item.resolvedMediaType,
                tmdb: container.tmdbService,
                prehrajTo: container.prehrajToService,
                persistence: container.persistence
            )
            viewModel = vm
            await vm.loadAll()
        }
        .onExitCommand {
            onDismiss()
        }
        .alert("Ukážka (YouTube)", isPresented: $showTrailerAlert) {
            Button("Zavrieť", role: .cancel) {}
        } message: {
            if let trailer = viewModel?.detail?.primaryTrailer {
                Text("Trailer: \(trailer.name)\n\(trailer.youtubeURL?.absoluteString ?? "")")
            }
        }
    }

    @ViewBuilder
    private func content(vm: DetailViewModel) -> some View {
        if vm.isLoadingDetail && vm.detail == nil {
            ProgressView("Načítavam informácie z TMDB…")
                .font(.system(size: 26))
                .tint(.white)
        } else if let error = vm.detailError, vm.detail == nil {
            SlovakRetryStateView(
                title: "Nepodarilo sa načítať detail",
                message: error
            ) {
                Task { await vm.loadAll() }
            }
        } else if let detail = vm.detail {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 52) {
                    headerSection(detail: detail, vm: vm)

                    if detail.mediaType == .tv && !detail.regularSeasons.isEmpty {
                        seasonsAndEpisodesSection(detail: detail, vm: vm)
                    }

                    mirrorsSection(vm: vm)

                    if let cast = detail.credits?.cast, !cast.isEmpty {
                        castSection(cast: Array(cast.prefix(15)))
                    }

                    if let similar = detail.similar?.results, !similar.isEmpty {
                        similarSection(items: similar)
                    }
                }
                .padding(.top, 70)
                .padding(.bottom, TVDesign.verticalSafeMargin + 40)
            }
        }
    }

    private func headerSection(detail: TMDBDetail, vm: DetailViewModel) -> some View {
        HStack(alignment: .top, spacing: 54) {
            AsyncCachedImage(url: detail.posterURL) {
                ShimmerPlaceholder(cornerRadius: 24)
            }
            .frame(width: 340, height: 510)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(TVDesign.specularBorder, lineWidth: 1.5)
            )
            .shadow(color: .black.opacity(0.6), radius: 30, y: 18)

            VStack(alignment: .leading, spacing: 22) {
                if let logo = detail.preferredLogoURL {
                    AsyncCachedImage(url: logo, contentMode: .fit) {
                        Text(detail.displayTitle)
                            .font(.system(size: 56, weight: .heavy))
                            .foregroundStyle(.white)
                    }
                    .frame(maxWidth: 620, maxHeight: 130, alignment: .leading)
                } else {
                    Text(detail.displayTitle)
                        .font(.system(size: 56, weight: .heavy))
                        .foregroundStyle(.white)
                }

                if detail.originalDisplayTitle.caseInsensitiveCompare(detail.displayTitle) != .orderedSame {
                    Text(detail.originalDisplayTitle)
                        .font(.system(size: 24, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                }

                HStack(spacing: 18) {
                    Label(detail.formattedRating, systemImage: "star.fill")
                        .foregroundStyle(TVDesign.vipGold)
                        .fontWeight(.bold)
                    if let year = detail.releaseYear {
                        Text("• \(String(year))")
                    }
                    if let runtime = detail.formattedRuntime {
                        Text("• \(runtime)")
                    }
                    if let genres = detail.genres, !genres.isEmpty {
                        Text("• " + genres.prefix(4).map(\.name).joined(separator: ", "))
                    }
                }
                .font(.system(size: 23))
                .foregroundStyle(.white.opacity(0.85))

                if let overview = detail.overview, !overview.isEmpty {
                    Text(overview)
                        .font(.system(size: 24))
                        .foregroundStyle(.white.opacity(0.82))
                        .lineSpacing(6)
                        .frame(maxWidth: 1020, alignment: .leading)
                }

                HStack(spacing: 22) {
                    Button {
                        Task {
                            if let launch = await vm.playBestMirror() {
                                container.launchPlayer(launch)
                            }
                        }
                    } label: {
                        Label("Prehrať teraz", systemImage: "play.fill")
                    }
                    .buttonStyle(GlassActionButtonStyle(isPrimary: true))
                    .disabled(vm.isLoadingMirrors)

                    Button {
                        vm.toggleLibrary()
                    } label: {
                        Label(
                            vm.isSavedInLibrary ? "V knižnici" : "+ Do knižnice",
                            systemImage: vm.isSavedInLibrary ? "checkmark" : "plus"
                        )
                    }
                    .buttonStyle(GlassActionButtonStyle(isPrimary: false))

                    if detail.primaryTrailer != nil {
                        Button {
                            showTrailerAlert = true
                        } label: {
                            Label("Trailer", systemImage: "film")
                        }
                        .buttonStyle(GlassActionButtonStyle(isPrimary: false))
                    }
                }
                .padding(.top, 10)
            }
        }
        .padding(.horizontal, TVDesign.horizontalSafeMargin)
    }

    private func seasonsAndEpisodesSection(detail: TMDBDetail, vm: DetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Série a epizódy")
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, TVDesign.horizontalSafeMargin)

            // Season tabs
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    ForEach(detail.regularSeasons) { season in
                        let isSelected = vm.selectedSeasonNumber == season.seasonNumber
                        Button {
                            Task { await vm.loadSeason(number: season.seasonNumber) }
                        } label: {
                            Text("Séria \(season.seasonNumber)")
                                .font(.system(size: 22, weight: isSelected ? .bold : .medium))
                                .foregroundStyle(isSelected ? Color.black : Color.white)
                                .padding(.horizontal, 26)
                                .padding(.vertical, 13)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(isSelected ? Color.white : Color.white.opacity(0.1))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, TVDesign.horizontalSafeMargin)
            }

            if vm.isLoadingSeason {
                ProgressView("Načítavam epizódy…")
                    .tint(.white)
                    .padding(.horizontal, TVDesign.horizontalSafeMargin)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 28) {
                        ForEach(vm.episodes) { ep in
                            let isSelected = vm.selectedEpisode?.id == ep.id
                            Button {
                                Task { await vm.selectEpisode(ep) }
                            } label: {
                                VStack(alignment: .leading, spacing: 10) {
                                    ZStack(alignment: .bottomLeading) {
                                        AsyncCachedImage(url: ep.stillURL) {
                                            ShimmerPlaceholder(cornerRadius: 16)
                                        }
                                        .frame(width: 360, height: 202)
                                        .clipped()

                                        LinearGradient(
                                            colors: [.clear, .black.opacity(0.75)],
                                            startPoint: .center,
                                            endPoint: .bottom
                                        )

                                        Text(ep.codeString)
                                            .font(.system(size: 18, weight: .heavy))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(.ultraThinMaterial, in: Capsule())
                                            .padding(12)
                                    }
                                    .frame(width: 360, height: 202)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                                    Text(ep.name)
                                        .font(.system(size: 21, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                        .frame(width: 360, alignment: .leading)

                                    if let ov = ep.overview, !ov.isEmpty {
                                        Text(ov)
                                            .font(.system(size: 17))
                                            .foregroundStyle(.white.opacity(0.65))
                                            .lineLimit(2)
                                            .frame(width: 360, alignment: .leading)
                                    }
                                }
                                .padding(14)
                                .background(
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .fill(isSelected ? Color.white.opacity(0.16) : Color.white.opacity(0.05))
                                )
                            }
                            .buttonStyle(TVFocusCardButtonStyle(cornerRadius: 20))
                        }
                    }
                    .padding(.horizontal, TVDesign.horizontalSafeMargin)
                    .padding(.vertical, 16)
                }
            }
        }
    }

    private func mirrorsSection(vm: DetailViewModel) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Zdrojové súbory")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(.white)
                    if let ep = vm.selectedEpisode {
                        Text("Prehraj.to zdroje pre \(ep.codeString) – \(ep.name)")
                            .font(.system(size: 20))
                            .foregroundStyle(.white.opacity(0.65))
                    } else {
                        Text("Automaticky spárované zdroje na Prehraj.to")
                            .font(.system(size: 20))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                }

                Spacer()

                Button {
                    Task { await vm.fetchMirrors() }
                } label: {
                    Label("Obnoviť zdroje", systemImage: "arrow.clockwise")
                }
                .buttonStyle(GlassActionButtonStyle(isPrimary: false))
            }
            .padding(.horizontal, TVDesign.horizontalSafeMargin)

            if vm.isLoadingMirrors {
                VStack(spacing: 14) {
                    ForEach(0..<4, id: \.self) { _ in
                        ShimmerPlaceholder(cornerRadius: 18)
                            .frame(height: 92)
                    }
                }
                .padding(.horizontal, TVDesign.horizontalSafeMargin)
            } else if let error = vm.mirrorError, vm.mirrors.isEmpty {
                HStack(spacing: 18) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(TVDesign.vipGold)
                    Text(error)
                        .font(.system(size: 23))
                        .foregroundStyle(.white.opacity(0.85))
                }
                .padding(28)
                .glassSurface(cornerRadius: 18)
                .padding(.horizontal, TVDesign.horizontalSafeMargin)
            } else {
                LazyVStack(spacing: 16) {
                    ForEach(vm.mirrors) { mirror in
                        MirrorRowView(
                            mirror: mirror,
                            isResolving: vm.resolvingMirrorId == mirror.id
                        ) {
                            Task {
                                if let launch = await vm.resolveAndBuildLaunchContext(for: mirror) {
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

    private func castSection(cast: [TMDBCastMember]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Obsadenie")
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, TVDesign.horizontalSafeMargin)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 28) {
                    ForEach(cast) { person in
                        VStack(spacing: 12) {
                            AsyncCachedImage(url: person.profileURL) {
                                Circle().fill(Color.white.opacity(0.1))
                            }
                            .frame(width: 140, height: 140)
                            .clipShape(Circle())
                            .overlay(Circle().strokeBorder(TVDesign.specularBorder, lineWidth: 1.5))

                            Text(person.name)
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)

                            if let role = person.character, !role.isEmpty {
                                Text(role)
                                    .font(.system(size: 16))
                                    .foregroundStyle(.white.opacity(0.6))
                                    .lineLimit(1)
                            }
                        }
                        .frame(width: 160)
                    }
                }
                .padding(.horizontal, TVDesign.horizontalSafeMargin)
            }
        }
    }

    private func similarSection(items: [TMDBMediaItem]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Podobné tituly")
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, TVDesign.horizontalSafeMargin)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 32) {
                    ForEach(items) { sim in
                        MediaPosterCardView(
                            item: sim,
                            width: 220,
                            height: 330,
                            onFocusColor: { container.updateAmbientColor($0) }
                        ) {
                            onSelectSimilar(sim)
                        }
                    }
                }
                .padding(.horizontal, TVDesign.horizontalSafeMargin)
                .padding(.vertical, 20)
            }
        }
    }
}
