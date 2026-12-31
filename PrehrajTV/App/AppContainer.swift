import Foundation
import Observation
import SwiftUI

enum MainTab: String, CaseIterable, Identifiable, Hashable {
    case home
    case movies
    case series
    case library
    case search
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return "Domov"
        case .movies: return "Filmy"
        case .series: return "Seriály"
        case .library: return "Knižnica"
        case .search: return "Hľadať"
        case .settings: return "Nastavenia"
        }
    }

    var systemImage: String {
        switch self {
        case .home: return "house.fill"
        case .movies: return "film.fill"
        case .series: return "tv.fill"
        case .library: return "bookmark.fill"
        case .search: return "magnifyingglass"
        case .settings: return "gearshape.fill"
        }
    }
}

@MainActor
@Observable
final class AppContainer {
    let tmdbService: TMDBServiceProtocol
    let prehrajToService: PrehrajToServiceProtocol
    let sessionManager: SessionManager
    let persistence: PersistenceStore
    let engineFactory: VideoEngineFactory

    var selectedTab: MainTab = .home
    var ambientColor: Color = Color(red: 0.16, green: 0.24, blue: 0.45)
    var activePlayerLaunch: PlayerLaunchContext?

    init() {
        let tmdb = TMDBService()
        let keychain = KeychainHelper()
        let prehraj = PrehrajToService(keychain: keychain)
        let session = SessionManager(prehrajToService: prehraj, keychain: keychain)
        let store = PersistenceStore()
        let factory = VideoEngineFactory()

        self.tmdbService = tmdb
        self.prehrajToService = prehraj
        self.sessionManager = session
        self.persistence = store
        self.engineFactory = factory
    }

    func bootstrap() async {
        await sessionManager.bootstrap()
    }

    func updateAmbientColor(_ color: Color) {
        withAnimation(.easeInOut(duration: 0.7)) {
            ambientColor = color
        }
    }

    func launchPlayer(_ context: PlayerLaunchContext) {
        activePlayerLaunch = context
    }

    func dismissPlayer() {
        activePlayerLaunch = nil
    }
}
