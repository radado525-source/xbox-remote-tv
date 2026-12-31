import Foundation

enum PrehrajToError: LocalizedError, Sendable {
    case invalidCredentials
    case premiumExpired
    case sourceUnavailable
    case sessionExpired
    case captchaOrTwoFactorRequired
    case networkError(String)
    case parsingError(String)
    case invalidCookieInput

    var errorDescription: String? {
        switch self {
        case .invalidCredentials:
            return "Neplatné prihlásenie"
        case .premiumExpired:
            return "Premium účet vypršal"
        case .sourceUnavailable:
            return "Zdroj nedostupný"
        case .sessionExpired:
            return "Vypršala platnosť relácie"
        case .captchaOrTwoFactorRequired:
            return "Vyžaduje sa overenie (CAPTCHA / 2FA). Použite možnosť 'Zadať session cookie' v Nastaveniach."
        case .networkError(let detail):
            return "Chyba siete (\(detail))"
        case .parsingError(let detail):
            return "Nepodarilo sa načítať dáta z Prehraj.to (\(detail))"
        case .invalidCookieInput:
            return "Neplatný formát session cookie."
        }
    }
}
