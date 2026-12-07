import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A fallback source for lyrics that Audio Station could not match.
public protocol OnlineLyricsProviding: Sendable {
    func fetchLyrics(for song: Song) async throws -> Lyrics?
}

public enum OnlineLyricsError: Error, Equatable, Sendable {
    case invalidURL
    case rateLimited
    case http(Int)
    case transport(String)
    case malformedResponse
}

/// Queries LRCLIB only after the caller has confirmed the server has no lyrics.
/// Successful responses are cached in Application Support and reused across launches.
public actor LRCLIBLyricsProvider: OnlineLyricsProviding {
    private let session: URLSession
    private let baseURL: URL
    private let cache: OnlineLyricsCache

    public init(
        session: URLSession? = nil,
        baseURL: URL = URL(string: "https://lrclib.net")!,
        cache: OnlineLyricsCache = OnlineLyricsCache()
    ) {
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 8
            configuration.timeoutIntervalForResource = 12
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            configuration.waitsForConnectivity = false
            self.session = URLSession(configuration: configuration)
        }
        self.baseURL = baseURL
        self.cache = cache
    }

    public func fetchLyrics(for song: Song) async throws -> Lyrics? {
        guard !song.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        let key = Self.cacheKey(for: song)
        if let cached = await cache.lyrics(forKey: key) {
            return cached
        }

        if let exact = try await fetchExactMatch(for: song),
           let lyrics = Self.bestMatch(in: [exact], for: song) {
            await cache.store(lyrics, forKey: key)
            return lyrics
        }

        let candidates = try await search(for: song)
        guard let lyrics = Self.bestMatch(in: candidates, for: song) else { return nil }
        await cache.store(lyrics, forKey: key)
        return lyrics
    }

    private func fetchExactMatch(for song: Song) async throws -> LRCLIBCandidate? {
        var parameters = [
            "track_name": song.title.trimmingCharacters(in: .whitespacesAndNewlines)
        ]
        let artist = song.effectiveArtist.trimmingCharacters(in: .whitespacesAndNewlines)
        if !artist.isEmpty {
            parameters["artist_name"] = artist
        }
        let album = song.album.trimmingCharacters(in: .whitespacesAndNewlines)
        if !album.isEmpty {
            parameters["album_name"] = album
        }
        if song.duration > 0, song.duration.isFinite {
            parameters["duration"] = String(Int(song.duration.rounded()))
        }

        guard let url = makeURL(path: "/api/get", query: parameters) else {
            throw OnlineLyricsError.invalidURL
        }
        guard let data = try await request(url, missingStatusCodes: [404]) else {
            return nil
        }
        do {
            return try JSONDecoder().decode(LRCLIBCandidate.self, from: data)
        } catch {
            throw OnlineLyricsError.malformedResponse
        }
    }

    private func search(for song: Song) async throws -> [LRCLIBCandidate] {
        let artist = song.effectiveArtist.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = song.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let query = [artist, title].filter { !$0.isEmpty }.joined(separator: " ")
        guard let url = makeURL(path: "/api/search", query: ["q": query]) else {
            throw OnlineLyricsError.invalidURL
        }
        guard let data = try await request(url, missingStatusCodes: [404]) else {
            return []
        }
        do {
            return try JSONDecoder().decode([LRCLIBCandidate].self, from: data)
        } catch {
            throw OnlineLyricsError.malformedResponse
        }
    }

    private func makeURL(path: String, query: [String: String]) -> URL? {
        guard var components = URLComponents(
            url: baseURL.appendingPathComponent(path),
            resolvingAgainstBaseURL: false
        ) else {
            return nil
        }
        components.queryItems = query
            .sorted { $0.key < $1.key }
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        return components.url
    }

    private func request(_ url: URL, missingStatusCodes: Set<Int>) async throws -> Data? {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 8
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("SynoMusic/1.0 (iOS; lyrics fallback)", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw OnlineLyricsError.transport(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw OnlineLyricsError.malformedResponse
        }
        if missingStatusCodes.contains(http.statusCode) {
            return nil
        }
        if http.statusCode == 429 {
            throw OnlineLyricsError.rateLimited
        }
        guard (200...299).contains(http.statusCode) else {
            throw OnlineLyricsError.http(http.statusCode)
        }
        return data
    }

    static func cacheKey(for song: Song) -> String {
        let duration = song.duration > 0 && song.duration.isFinite
            ? String(Int(song.duration.rounded()))
            : "0"
        return [
            normalize(song.title),
            normalize(song.effectiveArtist),
            normalize(song.album),
            duration
        ].joined(separator: "|")
    }

    static func bestMatch(in candidates: [LRCLIBCandidate], for song: Song) -> Lyrics? {
        let targetTitle = normalize(song.title)
        let targetArtist = normalize(song.effectiveArtist)
        let targetAlbum = normalize(song.album)

        let ranked = candidates.compactMap { candidate -> (LRCLIBCandidate, Double)? in
            guard !candidate.instrumental else { return nil }
            guard rawLyrics(from: candidate) != nil else { return nil }

            let titleScore = textMatch(targetTitle, normalize(candidate.trackName ?? ""))
            guard titleScore > 0 else { return nil }

            let artistScore = textMatch(targetArtist, normalize(candidate.artistName ?? ""))
            let albumScore = textMatch(targetAlbum, normalize(candidate.albumName ?? ""))
            guard artistScore > 0 || albumScore > 0 || (targetArtist.isEmpty && targetAlbum.isEmpty) else {
                return nil
            }

            var durationBonus: Double = 0
            if song.duration > 0, candidate.duration > 0 {
                let difference = abs(song.duration - candidate.duration)
                guard difference <= 8 else { return nil }
                if difference <= 1.5 {
                    durationBonus = 2
                } else if difference <= 4 {
                    durationBonus = 1
                }
            }

            let score = titleScore * 6 + artistScore * 4 + albumScore * 1.5 + durationBonus
            return (candidate, score)
        }
        .sorted { lhs, rhs in
            if lhs.1 == rhs.1 {
                let leftSynced = lhs.0.syncedLyrics?.nonEmpty != nil
                let rightSynced = rhs.0.syncedLyrics?.nonEmpty != nil
                return leftSynced && !rightSynced
            }
            return lhs.1 > rhs.1
        }

        guard let best = ranked.first?.0 else { return nil }
        guard let raw = rawLyrics(from: best) else { return nil }
        let parsed = LRCParser.parse(raw)
        return parsed.isEmpty ? nil : parsed
    }

    private static func rawLyrics(from candidate: LRCLIBCandidate) -> String? {
        if let synced = candidate.syncedLyrics?.nonEmpty {
            return synced
        }
        return candidate.plainLyrics?.nonEmpty
    }

    private static func textMatch(_ lhs: String, _ rhs: String) -> Double {
        guard !lhs.isEmpty, !rhs.isEmpty else { return 0 }
        if lhs == rhs { return 1 }
        if lhs.count >= 2, rhs.count >= 2, lhs.contains(rhs) || rhs.contains(lhs) {
            return 0.75
        }
        return 0
    }

    private static func normalize(_ value: String) -> String {
        let folded = value.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        return String(folded.unicodeScalars.filter(CharacterSet.alphanumerics.contains))
    }
}

struct LRCLIBCandidate: Decodable, Sendable {
    let trackName: String?
    let artistName: String?
    let albumName: String?
    let duration: TimeInterval
    let instrumental: Bool
    let plainLyrics: String?
    let syncedLyrics: String?

    private enum CodingKeys: String, CodingKey {
        case trackName
        case artistName
        case albumName
        case duration
        case instrumental
        case plainLyrics
        case syncedLyrics
    }

    init(
        trackName: String? = nil,
        artistName: String? = nil,
        albumName: String? = nil,
        duration: TimeInterval = 0,
        instrumental: Bool = false,
        plainLyrics: String? = nil,
        syncedLyrics: String? = nil
    ) {
        self.trackName = trackName
        self.artistName = artistName
        self.albumName = albumName
        self.duration = duration
        self.instrumental = instrumental
        self.plainLyrics = plainLyrics
        self.syncedLyrics = syncedLyrics
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        trackName = try container.decodeIfPresent(String.self, forKey: .trackName)
        artistName = try container.decodeIfPresent(String.self, forKey: .artistName)
        albumName = try container.decodeIfPresent(String.self, forKey: .albumName)
        duration = try container.decodeIfPresent(TimeInterval.self, forKey: .duration) ?? 0
        instrumental = try container.decodeIfPresent(Bool.self, forKey: .instrumental) ?? false
        plainLyrics = try container.decodeIfPresent(String.self, forKey: .plainLyrics)
        syncedLyrics = try container.decodeIfPresent(String.self, forKey: .syncedLyrics)
    }
}

public actor OnlineLyricsCache {
    private struct Entry: Codable {
        var lyrics: Lyrics
        var cachedAt: Date
        var accessedAt: Date
    }

    private let fileURL: URL
    private var entries: [String: Entry]?
    private let maximumEntryCount: Int

    public init(
        fileURL: URL? = nil,
        maximumEntryCount: Int = 300
    ) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let support = FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first ?? FileManager.default.temporaryDirectory
            self.fileURL = support
                .appendingPathComponent("SynoMusic", isDirectory: true)
                .appendingPathComponent("online-lyrics-cache.json")
        }
        self.maximumEntryCount = max(1, maximumEntryCount)
    }

    public func lyrics(forKey key: String) -> Lyrics? {
        loadIfNeeded()
        guard var entry = entries?[key] else { return nil }
        entry.accessedAt = Date()
        entries?[key] = entry
        return entry.lyrics
    }

    public func store(_ lyrics: Lyrics, forKey key: String) {
        guard !lyrics.isEmpty else { return }
        loadIfNeeded()
        let timestamp = Date()
        entries?[key] = Entry(lyrics: lyrics, cachedAt: timestamp, accessedAt: timestamp)

        if let entries, entries.count > maximumEntryCount {
            let overflow = entries.count - maximumEntryCount
            let oldestKeys = entries
                .sorted { $0.value.accessedAt < $1.value.accessedAt }
                .prefix(overflow)
                .map(\.key)
            for key in oldestKeys {
                self.entries?.removeValue(forKey: key)
            }
        }
        persist()
    }

    public func removeAll() {
        entries = [:]
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func loadIfNeeded() {
        guard entries == nil else { return }
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([String: Entry].self, from: data) else {
            entries = [:]
            return
        }
        entries = decoded
    }

    private func persist() {
        guard let entries, let data = try? JSONEncoder().encode(entries) else { return }
        let directory = fileURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Lyrics still work for this session when the cache cannot be written.
        }
    }
}

private extension String {
    var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
