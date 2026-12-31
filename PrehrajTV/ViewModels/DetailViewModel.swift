import Foundation
import Observation

@MainActor
@Observable
final class DetailViewModel {
    let tmdbId: Int
    let mediaType: MediaType

    private let tmdb: TMDBServiceProtocol
    private let prehrajTo: PrehrajToServiceProtocol
    private let persistence: PersistenceStore

    private(set) var detail: TMDBDetail?
    private(set) var selectedSeasonNumber: Int = 1
    private(set) var episodes: [TMDBEpisode] = []
    private(set) var selectedEpisode: TMDBEpisode?

    private(set) var mirrors: [StreamMirror] = []
    private(set) var isLoadingDetail = false
    private(set) var isLoadingSeason = false
    private(set) var isLoadingMirrors = false
    private(set) var resolvingMirrorId: String?

    private(set) var detailError: String?
    private(set) var mirrorError: String?

    init(
        tmdbId: Int,
        mediaType: MediaType,
        tmdb: TMDBServiceProtocol,
        prehrajTo: PrehrajToServiceProtocol,
        persistence: PersistenceStore
    ) {
        self.tmdbId = tmdbId
        self.mediaType = mediaType
        self.tmdb = tmdb
        self.prehrajTo = prehrajTo
        self.persistence = persistence
    }

    var isSavedInLibrary: Bool {
        persistence.isSaved(tmdbId: tmdbId, mediaType: mediaType)
    }

    func toggleLibrary() {
        guard let detail else { return }
        persistence.toggleSaved(item: detail.toMediaItem(explicitType: mediaType))
    }

    func loadAll() async {
        isLoadingDetail = true
        detailError = nil

        do {
            let fetched = try await tmdb.fetchDetails(id: tmdbId, type: mediaType)
            detail = fetched

            if mediaType == .tv {
                let firstSeason = fetched.regularSeasons.first?.seasonNumber ?? 1
                selectedSeasonNumber = firstSeason
                await loadSeason(number: firstSeason)
            } else {
                await fetchMirrors()
            }
        } catch {
            detailError = error.localizedDescription
        }

        isLoadingDetail = false
    }

    func loadSeason(number: Int) async {
        selectedSeasonNumber = number
        isLoadingSeason = true

        do {
            let seasonDetail = try await tmdb.fetchSeasonDetails(tvId: tmdbId, seasonNumber: number)
            episodes = seasonDetail.episodes
            if let first = episodes.first {
                selectedEpisode = first
                await fetchMirrors()
            }
        } catch {
            episodes = []
            selectedEpisode = nil
        }

        isLoadingSeason = false
    }

    func selectEpisode(_ episode: TMDBEpisode) async {
        selectedEpisode = episode
        await fetchMirrors()
    }

    func fetchMirrors() async {
        guard let detail else { return }
        isLoadingMirrors = true
        mirrorError = nil

        let seasonNum = mediaType == .tv ? (selectedEpisode?.seasonNumber ?? selectedSeasonNumber) : nil
        let epNum = mediaType == .tv ? selectedEpisode?.episodeNumber : nil

        do {
            let found = try await prehrajTo.searchMirrorsSmart(
                localizedTitle: detail.displayTitle,
                originalTitle: detail.originalDisplayTitle,
                year: detail.releaseYear,
                season: seasonNum,
                episode: epNum
            )
            mirrors = sortMirrorsByUserPreferences(found)
            if mirrors.isEmpty {
                mirrorError = "Na Prehraj.to sa nenašli žiadne zhodné súbory."
            }
        } catch {
            mirrorError = error.localizedDescription
            mirrors = []
        }

        isLoadingMirrors = false
    }

    func resolveAndBuildLaunchContext(for mirror: StreamMirror) async -> PlayerLaunchContext? {
        guard let detail else { return nil }
        resolvingMirrorId = mirror.id
        mirrorError = nil
        defer { resolvingMirrorId = nil }

        do {
            let resolved = try await prehrajTo.resolveStreamURL(for: mirror)
            let seasonNum = mediaType == .tv ? (selectedEpisode?.seasonNumber ?? selectedSeasonNumber) : nil
            let epNum = mediaType == .tv ? selectedEpisode?.episodeNumber : nil
            let resume = persistence.resumePosition(
                tmdbId: detail.id,
                mediaType: mediaType,
                season: seasonNum,
                episode: epNum
            )
            let epSubtitle: String? = selectedEpisode.map { "\($0.codeString) • \($0.name)" }

            return PlayerLaunchContext(
                tmdbId: detail.id,
                mediaType: mediaType,
                title: detail.displayTitle,
                subtitle: epSubtitle,
                originalTitle: detail.originalDisplayTitle,
                releaseYear: detail.releaseYear,
                posterPath: detail.posterPath,
                backdropPath: detail.backdropPath,
                seasonNumber: seasonNum,
                episodeNumber: epNum,
                seasonEpisodes: episodes,
                mirrors: mirrors,
                initialMirror: mirror,
                initialResolvedStream: resolved,
                resumePosition: resume
            )
        } catch {
            mirrorError = error.localizedDescription
            return nil
        }
    }

    func playBestMirror() async -> PlayerLaunchContext? {
        if mirrors.isEmpty {
            await fetchMirrors()
        }
        guard let first = mirrors.first else { return nil }
        return await resolveAndBuildLaunchContext(for: first)
    }

    private func sortMirrorsByUserPreferences(_ raw: [StreamMirror]) -> [StreamMirror] {
        let prefs = persistence.preferences
        return raw.sorted { lhs, rhs in
            let lScore = weightedScore(for: lhs, prefs: prefs)
            let rScore = weightedScore(for: rhs, prefs: prefs)
            if lScore != rScore { return lScore > rScore }
            return lhs.resolution > rhs.resolution
        }
    }

    private func weightedScore(for mirror: StreamMirror, prefs: UserPreferences) -> Double {
        var score = mirror.matchScore
        switch prefs.preferredResolution {
        case .autoHighest:
            break
        case .uhd4K:
            if mirror.resolution == .uhd4K { score += 15 }
        case .fhd1080:
            if mirror.resolution == .fhd1080 { score += 15 }
        case .hd720:
            if mirror.resolution == .hd720 { score += 15 }
        }

        switch prefs.preferredAudioLanguage {
        case .sk:
            if mirror.languages.contains(.sk) { score += 12 }
        case .cz:
            if mirror.languages.contains(.cz) { score += 12 }
        case .en:
            if mirror.languages.contains(.en) { score += 12 }
        }
        return score
    }
}
