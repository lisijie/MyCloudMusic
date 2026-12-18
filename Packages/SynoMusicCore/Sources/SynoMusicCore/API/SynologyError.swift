import Foundation

public enum SynologyError: LocalizedError, Equatable {
    case invalidConfiguration(String)
    case transport(String)
    case http(status: Int)
    case api(code: Int, message: String)
    case authentication(code: Int, message: String)
    case sessionExpired
    case audioStationUnavailable
    case playlistWritePermissionDenied
    case malformedResponse(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .invalidConfiguration(let detail):
            return detail
        case .transport(let detail):
            return String(localized: "Unable to connect to the NAS: \(detail)", bundle: .module, locale: AppLocalization.locale(for: .module))
        case .http(let status):
            return String(localized: "The NAS returned an unexpected status (HTTP \(status))", bundle: .module, locale: AppLocalization.locale(for: .module))
        case .api(_, let message):
            return message
        case .authentication(_, let message):
            return message
        case .sessionExpired:
            return String(localized: "Session expired. Please reconnect to the NAS.", bundle: .module, locale: AppLocalization.locale(for: .module))
        case .audioStationUnavailable:
            return String(localized: "Audio Station not found. Install and enable it in Synology Package Center first.", bundle: .module, locale: AppLocalization.locale(for: .module))
        case .playlistWritePermissionDenied:
            return String(localized: "The current account doesn't have permission to write playlists", bundle: .module, locale: AppLocalization.locale(for: .module))
        case .malformedResponse(let detail):
            return String(localized: "Unable to parse the data returned by the NAS: \(detail)", bundle: .module, locale: AppLocalization.locale(for: .module))
        case .cancelled:
            return String(localized: "Operation canceled", bundle: .module, locale: AppLocalization.locale(for: .module))
        }
    }

    public static func message(forAPICode code: Int) -> String {
        switch code {
        case 100: return String(localized: "The Synology API returned an unknown error", bundle: .module, locale: AppLocalization.locale(for: .module))
        case 101: return String(localized: "Invalid request parameters.", bundle: .module, locale: AppLocalization.locale(for: .module))
        case 102: return String(localized: "The NAS does not support this API. Check the DSM and Audio Station versions.", bundle: .module, locale: AppLocalization.locale(for: .module))
        case 103: return String(localized: "The NAS does not support this operation", bundle: .module, locale: AppLocalization.locale(for: .module))
        case 104: return String(localized: "Unsupported API version", bundle: .module, locale: AppLocalization.locale(for: .module))
        case 105: return String(localized: "You don't have permission to access this content. Enable Audio Station permissions for your account in DSM.", bundle: .module, locale: AppLocalization.locale(for: .module))
        case 106: return String(localized: "Session expired. Please reconnect.", bundle: .module, locale: AppLocalization.locale(for: .module))
        case 107: return String(localized: "Your account is signed in on another device.", bundle: .module, locale: AppLocalization.locale(for: .module))
        case 400: return String(localized: "Incorrect account or password.", bundle: .module, locale: AppLocalization.locale(for: .module))
        case 401: return String(localized: "This account has been deactivated.", bundle: .module, locale: AppLocalization.locale(for: .module))
        case 402: return String(localized: "This account doesn't have access permission.", bundle: .module, locale: AppLocalization.locale(for: .module))
        case 403: return String(localized: "Two-step verification is enabled for this account. Enter the verification code.", bundle: .module, locale: AppLocalization.locale(for: .module))
        case 404: return String(localized: "The verification code is incorrect or has expired", bundle: .module, locale: AppLocalization.locale(for: .module))
        case 407: return String(localized: "This IP is blocked. Please try again later.", bundle: .module, locale: AppLocalization.locale(for: .module))
        case 408: return String(localized: "Too many incorrect password attempts. Please try again later.", bundle: .module, locale: AppLocalization.locale(for: .module))
        default: return String(localized: "The NAS returned an error (code \(code))", bundle: .module, locale: AppLocalization.locale(for: .module))
        }
    }
}

public struct APIErrorInfo: Equatable, Sendable {
    public var code: Int
    public var message: String

    public init(code: Int, message: String) {
        self.code = code
        self.message = message
    }
}
