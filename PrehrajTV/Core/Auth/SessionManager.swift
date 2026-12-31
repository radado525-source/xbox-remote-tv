import Foundation
import Observation

@MainActor
@Observable
final class SessionManager {
    private let prehrajToService: PrehrajToServiceProtocol
    private let keychain: KeychainHelper

    private(set) var profile: AccountProfile?
    private(set) var isCheckingStatus: Bool = false
    private(set) var lastErrorMessage: String?

    var isAuthenticated: Bool { profile != nil }
    var isPremium: Bool { profile?.isPremium == true }

    init(prehrajToService: PrehrajToServiceProtocol, keychain: KeychainHelper = KeychainHelper()) {
        self.prehrajToService = prehrajToService
        self.keychain = keychain
        self.profile = keychain.loadProfile()
    }

    func bootstrap() async {
        await prehrajToService.restorePersistedCookies()
        if profile != nil || keychain.loadCookies() != nil {
            await refreshAccountStatus(silent: true)
        }
    }

    func login(username: String, password: String) async throws {
        isCheckingStatus = true
        lastErrorMessage = nil
        defer { isCheckingStatus = false }

        do {
            _ = try await prehrajToService.login(username: username, password: password)
            let updatedProfile = try await prehrajToService.fetchAccountStatus()
            profile = updatedProfile
        } catch {
            lastErrorMessage = error.localizedDescription
            throw error
        }
    }

    func importSessionCookies(_ cookieString: String) async throws {
        isCheckingStatus = true
        lastErrorMessage = nil
        defer { isCheckingStatus = false }

        do {
            let updatedProfile = try await prehrajToService.importSessionCookies(rawCookieHeader: cookieString)
            profile = updatedProfile
        } catch {
            lastErrorMessage = error.localizedDescription
            throw error
        }
    }

    func refreshAccountStatus(silent: Bool = false) async {
        isCheckingStatus = true
        if !silent { lastErrorMessage = nil }
        defer { isCheckingStatus = false }

        do {
            let updated = try await prehrajToService.fetchAccountStatus()
            profile = updated
        } catch {
            if !silent {
                lastErrorMessage = error.localizedDescription
            }
            if case PrehrajToError.sessionExpired = error {
                profile = nil
            }
        }
    }

    func logout() async {
        await prehrajToService.logout()
        profile = nil
        lastErrorMessage = nil
    }
}
