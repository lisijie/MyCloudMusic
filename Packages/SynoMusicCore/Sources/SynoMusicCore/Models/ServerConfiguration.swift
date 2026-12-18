import Foundation

/// Connection details for a Synology DiskStation running Audio Station.
public struct ServerConfiguration: Codable, Equatable, Sendable {
    public var host: String
    public var port: Int
    public var useHTTPS: Bool
    public var account: String
    public var allowSelfSignedCertificates: Bool
    public var displayName: String?
    /// When present, `host` is the QuickConnect ID on disk and the concrete
    /// DSM host after the client resolves the connection.
    public var quickConnectID: String?
    /// Audio Station library: `shared` for the shared music folder, `personal` for the user's own.
    public var library: String

    public init(
        host: String,
        port: Int = 5000,
        useHTTPS: Bool = false,
        account: String,
        allowSelfSignedCertificates: Bool = false,
        displayName: String? = nil,
        quickConnectID: String? = nil,
        library: String = "shared"
    ) {
        self.host = Self.normalizedHost(host)
        self.port = port
        self.useHTTPS = useHTTPS
        self.account = account
        self.allowSelfSignedCertificates = allowSelfSignedCertificates
        self.displayName = displayName
        self.quickConnectID = quickConnectID?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty
        self.library = library
    }

    public static func normalizedHost(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("http://") {
            value = String(value.dropFirst(7))
        } else if value.hasPrefix("https://") {
            value = String(value.dropFirst(8))
        }
        if let slash = value.firstIndex(of: "/") {
            value = String(value[..<slash])
        }
        if value.hasSuffix(":") { value.removeLast() }
        return value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A human readable, normalized base URL (no trailing slash).
    public var baseURL: URL? {
        guard !host.isEmpty else { return nil }
        let scheme = useHTTPS ? "https" : "http"
        let urlHost = host.contains(":") ? "[\(host)]" : host
        // Omit the default port so reverse proxies on 443/80 keep working.
        if (useHTTPS && port == 443) || (!useHTTPS && port == 80) {
            return URL(string: "\(scheme)://\(urlHost)")
        }
        return URL(string: "\(scheme)://\(urlHost):\(port)")
    }

    public var displayAddress: String {
        if let quickConnectID, !quickConnectID.isEmpty {
            return "QuickConnect · \(quickConnectID)"
        }
        return "\(useHTTPS ? "https" : "http")://\(host)\(port == (useHTTPS ? 443 : 80) ? "" : ":\(port)")"
    }

    public var usesQuickConnect: Bool {
        guard let quickConnectID else { return false }
        return !quickConnectID.isEmpty
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}

public struct AuthSession: Codable, Equatable, Sendable {
    public var sid: String
    public var synoToken: String?
    public var account: String
    public var createdAt: Date

    public init(sid: String, synoToken: String?, account: String, createdAt: Date = Date()) {
        self.sid = sid
        self.synoToken = synoToken
        self.account = account
        self.createdAt = createdAt
    }
}

public struct StreamSource: Sendable, Equatable {
    public var url: URL
    public var headers: [String: String]
    /// The container actually returned by the server. This differs from the
    /// song's source extension when Audio Station transcodes it.
    public var suggestedFileExtension: String?
    /// Origin partition for preventing stale playback callbacks from crossing accounts.
    public var cacheNamespace: String?

    public init(
        url: URL,
        headers: [String: String] = [:],
        suggestedFileExtension: String? = nil,
        cacheNamespace: String? = nil
    ) {
        self.url = url
        self.headers = headers
        self.suggestedFileExtension = suggestedFileExtension
        self.cacheNamespace = cacheNamespace
    }
}

/// Status of the connection to the NAS, surfaced in the UI.
public enum ConnectionState: Equatable, Sendable {
    case unconfigured
    case connecting
    case connected(nickname: String?, server: String)
    case demo
    case failed(message: String)

    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    public var isDemo: Bool { self == .demo }

    public var title: String {
        switch self {
        case .unconfigured: return String(localized: "Not Connected", bundle: .module, locale: AppLocalization.locale(for: .module))
        case .connecting: return String(localized: "Connecting…", bundle: .module, locale: AppLocalization.locale(for: .module))
        case .connected(let nickname, _): return nickname ?? String(localized: "Connected", bundle: .module, locale: AppLocalization.locale(for: .module))
        case .demo: return String(localized: "Demo mode", bundle: .module, locale: AppLocalization.locale(for: .module))
        case .failed: return String(localized: "Connection failed", bundle: .module, locale: AppLocalization.locale(for: .module))
        }
    }
}
