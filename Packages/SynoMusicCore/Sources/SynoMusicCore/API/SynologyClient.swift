import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Security)
import Security
#endif

/// Thin async client for the Synology DSM Web API, focused on Audio Station.
public actor SynologyClient {
    public enum HTTPMethod: String, Sendable {
        case get = "GET"
        case post = "POST"
    }

    public private(set) var configuration: ServerConfiguration?
    public private(set) var authSession: AuthSession?
    public private(set) var apiInfo: [String: SynologyAPIInfo] = [:]

    private var session: URLSession?
    private var trustDelegate: ServerTrustDelegate?

    public init() {}

    public var isAuthenticated: Bool { authSession != nil }

    public func connect(
        configuration: ServerConfiguration,
        password: String,
        otpCode: String? = nil
    ) async throws -> AuthSession {
        disconnectInternal()

        guard !configuration.account.isEmpty else {
            throw SynologyError.invalidConfiguration(String(localized: "Enter your DSM account.", bundle: .module, locale: AppLocalization.locale(for: .module)))
        }
        guard !password.isEmpty else {
            throw SynologyError.invalidConfiguration(String(localized: "Enter your DSM password.", bundle: .module, locale: AppLocalization.locale(for: .module)))
        }
        guard configuration.usesQuickConnect || !configuration.host.isEmpty else {
            throw SynologyError.invalidConfiguration(String(localized: "Enter the NAS address.", bundle: .module, locale: AppLocalization.locale(for: .module)))
        }

        var resolvedConfiguration = configuration
        if let quickConnectID = configuration.quickConnectID {
            let normalizedID = try QuickConnectResolver.normalizedID(quickConnectID)
            let resolvedURL = try await QuickConnectResolver.resolve(
                quickConnectID: normalizedID,
                allowSelfSignedCertificates: configuration.allowSelfSignedCertificates
            )
            guard let host = resolvedURL.host else {
                throw SynologyError.transport(String(localized: "QuickConnect returned an invalid NAS address", bundle: .module, locale: AppLocalization.locale(for: .module)))
            }
            resolvedConfiguration.host = host
            resolvedConfiguration.port = resolvedURL.port
                ?? (resolvedURL.scheme == "https" ? 443 : 80)
            resolvedConfiguration.useHTTPS = resolvedURL.scheme == "https"
            resolvedConfiguration.quickConnectID = normalizedID
        }

        guard let baseURL = resolvedConfiguration.baseURL else {
            throw SynologyError.invalidConfiguration(String(localized: "Enter the NAS address.", bundle: .module, locale: AppLocalization.locale(for: .module)))
        }

        self.configuration = resolvedConfiguration
        let delegate = ServerTrustDelegate(
            expectedHost: resolvedConfiguration.host,
            allowSelfSigned: resolvedConfiguration.allowSelfSignedCertificates
        )
        trustDelegate = delegate

        let urlConfiguration = URLSessionConfiguration.default
        urlConfiguration.timeoutIntervalForRequest = 30
        urlConfiguration.timeoutIntervalForResource = 90
        urlConfiguration.httpCookieStorage = HTTPCookieStorage.shared
        urlConfiguration.httpShouldSetCookies = true
        urlConfiguration.requestCachePolicy = .reloadIgnoringLocalCacheData
        urlConfiguration.waitsForConnectivity = false
        urlConfiguration.httpAdditionalHeaders = ["User-Agent": "SynoMusic/1.0 (iOS)"]
        let session = URLSession(configuration: urlConfiguration, delegate: delegate, delegateQueue: nil)
        self.session = session

        do {
            apiInfo = try await fetchAPIInfo(baseURL: baseURL)
        } catch {
            disconnectInternal()
            throw error
        }

        guard apiInfo[AudioStationAPI.song] != nil else {
            disconnectInternal()
            throw SynologyError.audioStationUnavailable
        }

        var parameters: [String: String] = [
            "account": resolvedConfiguration.account,
            "passwd": password,
            "session": "AudioStation",
            "format": "cookie",
            "enable_syno_token": "yes",
            "device_name": "SynoMusic"
        ]
        if let otpCode, !otpCode.isEmpty {
            parameters["otp_code"] = otpCode
        }

        do {
            let data = try await requestData(
                api: AudioStationAPI.auth,
                method: "login",
                version: resolvedVersion(AudioStationDefaults.authVersion, for: AudioStationAPI.auth),
                parameters: parameters,
                httpMethod: .post,
                authenticated: false
            )
            guard var auth = try SynologyParser.parseAuth(data, account: resolvedConfiguration.account) else {
                throw SynologyError.malformedResponse(String(localized: "Signed in, but no session id was returned.", bundle: .module, locale: AppLocalization.locale(for: .module)))
            }
            if auth.sid.isEmpty, let sid = sessionCookieSID(baseURL: baseURL) {
                auth.sid = sid
            }
            guard !auth.sid.isEmpty else {
                throw SynologyError.malformedResponse(String(localized: "Signed in, but no session id was returned.", bundle: .module, locale: AppLocalization.locale(for: .module)))
            }
            authSession = auth

            // Make sure Audio Station really is reachable with this session;
            // this also warms up the cookie jar for cover/stream requests.
            _ = try? await requestData(
                api: AudioStationAPI.info,
                method: "getinfo",
                version: resolvedVersion(AudioStationDefaults.infoVersion, for: AudioStationAPI.info),
                parameters: [:]
            )

            return auth
        } catch {
            disconnectInternal()
            if let synologyError = error as? SynologyError {
                switch synologyError {
                case .api(let code, let message) where (400...408).contains(code):
                    throw SynologyError.authentication(code: code, message: message)
                default:
                    throw synologyError
                }
            }
            throw error
        }
    }

    public func disconnect() async {
        if let session, let configuration, authSession != nil {
            _ = try? await requestData(
                api: AudioStationAPI.auth,
                method: "logout",
                version: resolvedVersion(AudioStationDefaults.authVersion, for: AudioStationAPI.auth),
                parameters: ["session": "AudioStation"],
                httpMethod: .post,
                urlSession: session,
                configuration: configuration
            )
        }
        disconnectInternal()
    }

    /// Fetches one page of songs from the Audio Station library.
    public func fetchSongs(offset: Int, limit: Int) async throws -> JSONPayload {
        try await requestData(
            api: AudioStationAPI.song,
            method: "list",
            version: resolvedVersion(AudioStationDefaults.songVersion, for: AudioStationAPI.song),
            parameters: [
                "offset": String(offset),
                "limit": String(limit),
                "additional": "song_tag,song_audio,song_rating",
                "library": configuration?.library ?? "shared"
            ]
        )
    }

    public func fetchPlaylists() async throws -> JSONPayload {
        try await requestData(
            api: AudioStationAPI.playlist,
            method: "list",
            version: resolvedVersion(AudioStationDefaults.playlistVersion, for: AudioStationAPI.playlist),
            parameters: [
                "offset": "0",
                "limit": "100000",
                "additional": "song_tag,song_audio,song_rating",
                "library": "all"
            ]
        )
    }

    public func fetchPlaylistSongs(id: String) async throws -> JSONPayload {
        try await requestData(
            api: AudioStationAPI.playlist,
            method: "getinfo",
            version: resolvedVersion(AudioStationDefaults.playlistVersion, for: AudioStationAPI.playlist),
            parameters: [
                "id": id,
                "offset": "0",
                "limit": "100000",
                "additional": "songs,songs_song_tag,songs_song_audio",
                "library": "all"
            ]
        )
    }

    public func createPlaylist(named name: String, songIDs: [String]) async throws -> String {
        let data: JSONPayload
        do {
            data = try await requestData(
            api: AudioStationAPI.playlist,
            method: "create",
            version: resolvedVersion(AudioStationDefaults.playlistVersion, for: AudioStationAPI.playlist),
            parameters: [
                "name": name,
                // 创建的是个人歌单：Audio Station 用 library 区分个人歌单与群组歌单，
                // 传用户的音乐库选项（shared）会被服务端以 105 无权限拒绝。
                "library": "personal"
            ],
            httpMethod: .post
            )
        } catch {
            throw playlistWriteError(error)
        }
        guard let id = data.firstNonEmptyString("id") else {
            throw SynologyError.malformedResponse(String(localized: "Playlist created, but no playlist ID was returned", bundle: .module, locale: AppLocalization.locale(for: .module)))
        }
        do {
            if !songIDs.isEmpty {
                try await replacePlaylistSongs(id: id, songIDs: songIDs)
            }
            return id
        } catch {
            _ = try? await deletePlaylist(id: id)
            throw playlistWriteError(error)
        }
    }

    public func replacePlaylist(id: String, named name: String, songIDs: [String]) async throws {
        do {
            _ = try await requestData(
                api: AudioStationAPI.playlist,
                method: "rename",
                version: resolvedVersion(AudioStationDefaults.playlistVersion, for: AudioStationAPI.playlist),
                parameters: ["id": id, "new_name": name],
                httpMethod: .post
            )
            try await replacePlaylistSongs(id: id, songIDs: songIDs)
        } catch {
            throw playlistWriteError(error)
        }
    }

    public func updatePlaylistSongs(id: String, songIDs: [String]) async throws {
        do {
            try await replacePlaylistSongs(id: id, songIDs: songIDs)
        } catch {
            throw playlistWriteError(error)
        }
    }

    public func deletePlaylist(id: String) async throws {
        do {
            _ = try await requestData(
                api: AudioStationAPI.playlist,
                method: "delete",
                version: resolvedVersion(AudioStationDefaults.playlistVersion, for: AudioStationAPI.playlist),
                parameters: ["id": id],
                httpMethod: .post
            )
        } catch {
            throw playlistWriteError(error)
        }
    }

    private func replacePlaylistSongs(id: String, songIDs: [String]) async throws {
        // updatesongs 的完整替换语义：从第 0 首开始，limit=-1 表示一直到末尾，
        // 用 songs 里的歌曲 id 顺序整体替换整个歌单；library 必须是 personal。
        _ = try await requestData(
            api: AudioStationAPI.playlist,
            method: "updatesongs",
            version: resolvedVersion(AudioStationDefaults.playlistVersion, for: AudioStationAPI.playlist),
            parameters: [
                "id": id,
                "library": "personal",
                "offset": "0",
                "limit": "-1",
                "songs": songIDs.joined(separator: ",")
            ],
            httpMethod: .post
        )
    }

    private func playlistWriteError(_ error: Error) -> Error {
        switch error {
        case SynologyError.api(let code, _) where code == 105 || code == 160:
            return SynologyError.playlistWritePermissionDenied
        case SynologyError.authentication(let code, _) where code == 403:
            return SynologyError.playlistWritePermissionDenied
        case SynologyError.http(let status) where status == 403:
            return SynologyError.playlistWritePermissionDenied
        default:
            return error
        }
    }

    public func fetchLyrics(songID: String) async throws -> String? {
        let data = try await requestData(
            api: AudioStationAPI.lyrics,
            method: "getlyrics",
            version: resolvedVersion(AudioStationDefaults.lyricsVersion, for: AudioStationAPI.lyrics),
            parameters: ["id": songID],
            timeout: 4
        )
        return SynologyParser.parseLyrics(from: data)
    }

    /// A URL that can be handed to `AVPlayer`. The session id and SynoToken are
    /// included as query parameters because AVFoundation does not always send
    /// the app's cookies on media requests.
    public func streamURL(for songID: String) throws -> StreamSource {
        guard let configuration, let authSession else {
            throw SynologyError.sessionExpired
        }
        return try Self.streamSource(
            for: Song(
                id: songID,
                title: "",
                artist: "",
                album: "",
                fileExtension: "mp3"
            ),
            configuration: configuration,
            authSession: authSession,
            apiInfo: apiInfo,
            version: resolvedVersion(AudioStationDefaults.streamVersion, for: AudioStationAPI.stream)
        )
    }

    /// Selects direct streaming for AVFoundation-compatible files and asks
    /// Audio Station to transcode formats such as APE to MP3. CUE-backed
    /// tracks use their Audio Station song id, so each cue entry can be
    /// streamed independently once the server has indexed the cue sheet.
    public func streamURL(for song: Song) throws -> StreamSource {
        guard let configuration, let authSession else {
            throw SynologyError.sessionExpired
        }
        let transcode = song.requiresServerTranscoding
        return try Self.streamSource(
            for: song,
            configuration: configuration,
            authSession: authSession,
            apiInfo: apiInfo,
            version: transcode
                ? resolvedVersion(1, for: AudioStationAPI.stream)
                : resolvedVersion(AudioStationDefaults.streamVersion, for: AudioStationAPI.stream)
        )
    }

    static func streamSource(
        for song: Song,
        configuration: ServerConfiguration,
        authSession: AuthSession,
        apiInfo: [String: SynologyAPIInfo],
        version: Int
    ) throws -> StreamSource {
        guard let baseURL = configuration.baseURL else {
            throw SynologyError.invalidConfiguration(String(localized: "Invalid NAS address", bundle: .module, locale: AppLocalization.locale(for: .module)))
        }
        let transcode = song.requiresServerTranscoding
        let extensionName = transcode
            ? "mp3"
            : Self.safeExtension(song.fileExtension.isEmpty ? song.codec : song.fileExtension)
        var parameters: [String: String] = [
            "api": AudioStationAPI.stream,
            "method": transcode ? "transcode" : "stream",
            "version": String(version),
            "id": song.id,
            "_sid": authSession.sid,
            "_dc": String(Int(Date().timeIntervalSince1970))
        ]
        if transcode {
            parameters["format"] = "mp3"
            parameters["bitrate"] = "320000"
        }
        if let token = authSession.synoToken, !token.isEmpty {
            parameters["SynoToken"] = token
        }
        let path = apiInfo[AudioStationAPI.stream]?.path ?? AudioStationAPI.streamPath
        let url = Self.buildURL(
            baseURL: baseURL,
            path: path,
            pathComponent: "0.\(extensionName)",
            parameters: parameters
        )
        var headers = ["User-Agent": "SynoMusic/1.0 (iOS)"]
        if let token = authSession.synoToken, !token.isEmpty {
            headers["X-SYNO-TOKEN"] = token
        }
        return StreamSource(
            url: url,
            headers: headers,
            suggestedFileExtension: extensionName
        )
    }

    public func coverURL(for songID: String, size: String? = nil) throws -> URL {
        var parameters = ["id": songID]
        if let size { parameters["size"] = size }
        return try coverURL(method: "getsongcover", parameters: parameters)
    }

    public func albumCoverURL(for albumName: String, artist albumArtist: String) throws -> URL {
        try coverURL(
            method: "getcover",
            parameters: [
                "view": "default",
                "album_name": albumName,
                "album_artist_name": albumArtist
            ]
        )
    }

    public func artistCoverURL(for artistName: String) throws -> URL {
        try coverURL(
            method: "getcover",
            parameters: [
                "view": "default",
                "artist_name": artistName
            ]
        )
    }

    private func coverURL(method: String, parameters: [String: String]) throws -> URL {
        guard let configuration, let authSession else {
            throw SynologyError.sessionExpired
        }
        guard let baseURL = configuration.baseURL else {
            throw SynologyError.invalidConfiguration(String(localized: "Invalid NAS address", bundle: .module, locale: AppLocalization.locale(for: .module)))
        }
        var query: [String: String] = [
            "api": AudioStationAPI.cover,
            "method": method,
            "version": String(resolvedVersion(AudioStationDefaults.coverVersion, for: AudioStationAPI.cover)),
            "_sid": authSession.sid
        ]
        query.merge(parameters) { _, new in new }
        if let token = authSession.synoToken, !token.isEmpty {
            query["SynoToken"] = token
        }
        let path = apiInfo[AudioStationAPI.cover]?.path ?? AudioStationAPI.coverPath
        return Self.buildURL(baseURL: baseURL, path: path, parameters: query)
    }

    /// Used for connection diagnostics from the settings screen.
    public func audioStationInfo() async throws -> JSONPayload {
        try await requestData(
            api: AudioStationAPI.info,
            method: "getinfo",
            version: resolvedVersion(AudioStationDefaults.infoVersion, for: AudioStationAPI.info),
            parameters: [:]
        )
    }

    // MARK: - Requests

    private func requestData(
        api: String,
        method: String,
        version: Int,
        parameters: [String: String],
        httpMethod: HTTPMethod = .get,
        authenticated: Bool = true,
        urlSession: URLSession? = nil,
        configuration: ServerConfiguration? = nil,
        timeout: TimeInterval = 60
    ) async throws -> JSONPayload {
        let configuration = configuration ?? self.configuration
        let session = urlSession ?? self.session
        guard let configuration, let baseURL = configuration.baseURL, let session else {
            throw SynologyError.invalidConfiguration(String(localized: "Not connected to NAS", bundle: .module, locale: AppLocalization.locale(for: .module)))
        }

        var parameters = parameters
        parameters["api"] = api
        parameters["method"] = method
        parameters["version"] = String(version)

        var headers: [String: String] = [
            "Accept": "application/json",
            "User-Agent": "SynoMusic/1.0 (iOS)"
        ]
        if authenticated, let authSession {
            parameters["_sid"] = authSession.sid
            if let token = authSession.synoToken, !token.isEmpty {
                parameters["SynoToken"] = token
                headers["X-SYNO-TOKEN"] = token
            }
        }

        let path = apiInfo[api]?.path ?? Self.fallbackPath(for: api)
        let url = Self.buildURL(baseURL: baseURL, path: path, parameters: httpMethod == .get ? parameters : [:])

        var request = URLRequest(url: url)
        request.httpMethod = httpMethod.rawValue
        request.timeoutInterval = timeout
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        if httpMethod == .post {
            request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = Self.formEncoded(parameters).data(using: .utf8)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw SynologyError.cancelled
        } catch {
            throw SynologyError.transport(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            if http.statusCode == 401 || http.statusCode == 403 {
                throw SynologyError.authentication(code: http.statusCode, message: String(localized: "The NAS rejected the request (HTTP \(http.statusCode))", bundle: .module, locale: AppLocalization.locale(for: .module)))
            }
            throw SynologyError.http(status: http.statusCode)
        }

        let payload: JSONPayload
        do {
            payload = try SynologyJSON.object(from: data)
        } catch {
            // Some Audio Station endpoints return plain text (notably lyrics).
            if let text = String(data: data, encoding: .utf8), !text.isEmpty {
                return JSONPayload(text)
            }
            throw error
        }

        do {
            return try SynologyJSON.data(from: payload)
        } catch SynologyError.api(let code, _) where code == 106 || code == 107 || code == 119 {
            throw SynologyError.sessionExpired
        }
    }

    private func fetchAPIInfo(baseURL: URL) async throws -> [String: SynologyAPIInfo] {
        guard let session else { return [:] }
        let parameters = [
            "api": AudioStationAPI.apiInfo,
            "version": "1",
            "method": "query",
            "query": AudioStationAPI.discoverList
        ]
        let url = Self.buildURL(baseURL: baseURL, path: "query.cgi", parameters: parameters)
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("SynoMusic/1.0 (iOS)", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw SynologyError.transport(error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw SynologyError.http(status: http.statusCode)
        }
        let payload = try SynologyJSON.object(from: data)
        let infoData = try SynologyJSON.data(from: payload)
        return SynologyParser.parseAPIInfo(from: infoData)
    }

    private func resolvedVersion(_ desired: Int, for api: String) -> Int {
        guard let info = apiInfo[api] else { return desired }
        return min(max(desired, info.minVersion), info.maxVersion)
    }

    private func sessionCookieSID(baseURL: URL) -> String? {
        let cookies = HTTPCookieStorage.shared.cookies(for: baseURL) ?? []
        return cookies.first(where: { $0.name == "id" })?.value
    }

    private func disconnectInternal() {
        session?.invalidateAndCancel()
        session = nil
        trustDelegate = nil
        authSession = nil
        configuration = nil
        apiInfo = [:]
    }

    // MARK: - URL helpers

    static func buildURL(
        baseURL: URL,
        path: String,
        pathComponent: String? = nil,
        parameters: [String: String]
    ) -> URL {
        var url = baseURL
        url.appendPathComponent("webapi")
        for component in path.split(separator: "/") {
            url.appendPathComponent(String(component))
        }
        if let pathComponent, !pathComponent.isEmpty {
            url.appendPathComponent(pathComponent)
        }
        guard !parameters.isEmpty else { return url }
        let query = parameters
            .sorted { $0.key < $1.key }
            .map { "\(percentEncode($0.key))=\(percentEncode($0.value))" }
            .joined(separator: "&")
        return URL(string: url.absoluteString + "?" + query) ?? url
    }

    static func safeExtension(_ value: String) -> String {
        let normalized = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !normalized.isEmpty, normalized.count <= 10,
              normalized.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else {
            return "mp3"
        }
        return normalized
    }

    static func formEncoded(_ parameters: [String: String]) -> String {
        parameters
            .sorted { $0.key < $1.key }
            .map { "\(percentEncode($0.key))=\(percentEncode($0.value))" }
            .joined(separator: "&")
    }

    static func percentEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    static func fallbackPath(for api: String) -> String {
        switch api {
        case AudioStationAPI.song: return AudioStationAPI.songPath
        case AudioStationAPI.playlist: return AudioStationAPI.playlistPath
        case AudioStationAPI.cover: return AudioStationAPI.coverPath
        case AudioStationAPI.stream: return AudioStationAPI.streamPath
        case AudioStationAPI.lyrics: return AudioStationAPI.lyricsPath
        case AudioStationAPI.info: return AudioStationAPI.infoPath
        case AudioStationAPI.auth: return "auth.cgi"
        default: return "entry.cgi"
        }
    }
}

/// Accepts a self-signed certificate only for the exact NAS host the user
/// configured and only when they explicitly enabled the option.
private final class ServerTrustDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    let expectedHost: String
    let allowSelfSigned: Bool

    init(expectedHost: String, allowSelfSigned: Bool) {
        self.expectedHost = expectedHost
        self.allowSelfSigned = allowSelfSigned
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        let host = challenge.protectionSpace.host
        guard allowSelfSigned, host == expectedHost || host == "\(expectedHost)" else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        var error: CFError?
        if SecTrustEvaluateWithError(trust, &error) {
            completionHandler(.performDefaultHandling, nil)
        } else {
            completionHandler(.useCredential, URLCredential(trust: trust))
        }
    }
}
