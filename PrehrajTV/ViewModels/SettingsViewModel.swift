import Foundation
import Observation

@MainActor
@Observable
final class SettingsViewModel {
    let sessionManager: SessionManager
    let persistence: PersistenceStore

    var usernameInput: String = ""
    var passwordInput: String = ""
    var cookieInput: String = ""

    var showLoginSheet: Bool = false
    var showCookieImportSheet: Bool = false
    var isSubmittingAuth: Bool = false
    var authFeedbackMessage: String?
    var cacheClearedBanner: Bool = false

    init(sessionManager: SessionManager, persistence: PersistenceStore) {
        self.sessionManager = sessionManager
        self.persistence = persistence
    }

    var profile: AccountProfile? { sessionManager.profile }
    var isAuthenticated: Bool { sessionManager.isAuthenticated }
    var isPremium: Bool { sessionManager.isPremium }

    func submitLogin() async {
        isSubmittingAuth = true
        authFeedbackMessage = nil
        defer { isSubmittingAuth = false }

        do {
            try await sessionManager.login(username: usernameInput, password: passwordInput)
            passwordInput = ""
            showLoginSheet = false
            authFeedbackMessage = "Prihlásenie úspešné."
        } catch {
            authFeedbackMessage = error.localizedDescription
        }
    }

    func submitCookieImport() async {
        isSubmittingAuth = true
        authFeedbackMessage = nil
        defer { isSubmittingAuth = false }

        do {
            try await sessionManager.importSessionCookies(cookieInput)
            cookieInput = ""
            showCookieImportSheet = false
            authFeedbackMessage = "Session cookie bola overená a uložená."
        } catch {
            authFeedbackMessage = error.localizedDescription
        }
    }

    func refreshAccount() async {
        authFeedbackMessage = nil
        await sessionManager.refreshAccountStatus(silent: false)
        if let err = sessionManager.lastErrorMessage {
            authFeedbackMessage = err
        }
    }

    func logout() async {
        await sessionManager.logout()
        authFeedbackMessage = "Účet bol odhlásený."
    }

    func clearCache() {
        persistence.clearCaches()
        cacheClearedBanner = true
        Task {
            try? await Task.sleep(for: .seconds(3))
            cacheClearedBanner = false
        }
    }
}
