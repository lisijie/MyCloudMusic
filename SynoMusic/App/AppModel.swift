import SwiftUI
import SynoMusicCore
import Observation
import UIKit
import ImageIO

@MainActor
@Observable
final class AppModel {
    enum LyricsSource: Equatable, Sendable {
        case audioStation
        case lrclib
    }

    enum Tab: String, CaseIterable, Hashable {
        case home
        case playlists
        case favorites
        case artists
        case profile

        var title: String {
            switch self {
            case .home: return String(localized: "Home")
            case .playlists: return String(localized: "Playlists")
            case .favorites: return String(localized: "Favorites")
            case .artists: return String(localized: "Artists")
            case .profile: return String(localized: "My")
            }
        }

        var icon: String {
            switch self {
            case .home: return "house"
            case .playlists: return "music.note.list"
            case .favorites: return "heart"
            case .artists: return "person.wave.2"
            case .profile: return "person.crop.circle"
            }
        }

        var selectedIcon: String {
            switch self {
            case .home: return "house.fill"
            case .playlists: return "music.note.list"
            case .favorites: return "heart.fill"
            case .artists: return "person.wave.2.fill"
            case .profile: return "person.crop.circle.fill"
            }
        }
    }

    // MARK: - UI state

    var selectedTab: Tab = .home
    var showPlayer = false
    var showSearch = false
    var showLogin = false
    var showOnboarding = false
    var showQueue = false
    var appearance: Appearance = .system
    var artistLayout: ArtistLayout = .grid
    var onlineLyricsEnabled = true
    var audioCacheLimitBytes: Int64 = AudioCache.defaultLimitBytes
    var audioCacheUsedBytes: Int64 = 0
    var artworkRevision = 0
    var artworkCacheUsedBytes: Int64 = 0
    var artworkCacheCompleted = 0
    var artworkCacheTotal = 0
    var artworkCacheFailures = 0
    var artworkCacheError: String?
    var isCachingArtwork = false
    var connection: ConnectionState = .unconfigured
    var isSyncing = false
    var syncProgress = ""
    var syncError: String?
    var toast: ToastMessage?
    var searchHistory: [String] = []
    var sleepTimerEnd: Date?

    // MARK: - Library state

    var library: MusicLibrary = .empty {
        didSet {
            if oldValue.syncedAt != library.syncedAt { verifiedLibrarySongIDs = nil }
            libraryRevision &+= 1
            searchIndex?.cancel()
            searchIndex = nil
            summaryTask?.cancel()
            let snapshot = library
            let revision = libraryRevision
            if snapshot.songs.isEmpty || connection.isDemo {
                summary = LibrarySummary(.empty)
            }
            summaryTask = Task {
                let result = await Task.detached(priority: .userInitiated) { LibrarySummary(snapshot) }.value
                guard !Task.isCancelled, revision == libraryRevision else { return }
                summary = result
                artworkCacheTotal = result.artworkSources.count
            }
        }
    }
    private(set) var libraryRevision = 0
    @ObservationIgnored private var searchIndex: Task<MusicSearchIndex, Never>?
    @ObservationIgnored private var searchIndexKey: SearchIndexKey?
    private var verifiedLibrarySongIDs: Set<String>?
    var favorites: [Song] = []
    var favoriteIDs: Set<String> = []
    var recentSongs: [Song] = []
    private(set) var homeListening = HomeListening()
    var lastPlayedAt: Date?
    var cachedSongs: [Song] = []
    var localPlaylists: [Playlist] = []
    private var syncedPlaylistIDs: Set<String> = []
    private var playlistWriteDeniedNamespace: String?

    var playlistsAreLocalOnly: Bool {
        connection.isDemo || playlistWriteDeniedNamespace == artworkNamespace
    }
    private var summary = LibrarySummary(.empty)
    @ObservationIgnored private var summaryTask: Task<Void, Never>?
    @ObservationIgnored private var mixTask: Task<Void, Never>?
    var currentLyrics: Lyrics?
    var lyricsSource: LyricsSource?
    var lyricsLoading = false
    var playlistSongsCache: [String: [Song]] = [:]
    var playlistLoadingIDs: Set<String> = []
    var serverDescription: String?

    // MARK: - Dependencies

    @ObservationIgnored let player: PlayerEngine
    @ObservationIgnored private let router: ServiceRouter
    @ObservationIgnored private let database: MusicDatabase
    @ObservationIgnored private let audioCache: AudioCache
    @ObservationIgnored private let playbackStateStore = PlaybackStateStore()
    @ObservationIgnored private let networkConnectivity = NetworkConnectivity()
    @ObservationIgnored private let credentials = KeychainCredentialStore()
    @ObservationIgnored private let preferencesStore = PreferencesStore()
    @ObservationIgnored private let onlineLyricsProvider = LRCLIBLyricsProvider()

    @ObservationIgnored private var preferences = AppPreferences()
    @ObservationIgnored private var client: SynologyClient?
    @ObservationIgnored private var connectionTask: Task<Void, Error>?
    @ObservationIgnored private var nowPlaying: NowPlayingController?
    @ObservationIgnored private var didBootstrap = false
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    @ObservationIgnored private var lyricsTask: Task<Void, Never>?
    @ObservationIgnored private var favoriteAudioCacheTask: Task<Void, Never>?
    @ObservationIgnored private var favoriteAudioCacheEpoch = 0
    @ObservationIgnored private var nextTrackPrefetchTask: Task<Void, Never>?
    @ObservationIgnored private var restoredPlaybackNamespace: String?
    @ObservationIgnored private let artworkCache = ArtworkCache()
    @ObservationIgnored private let artworkImages = NSCache<NSString, UIImage>()
    @ObservationIgnored private var artworkNamespace = "unconfigured"
    @ObservationIgnored private var artworkQueue = ArtworkQueue()
    @Observable final class CoverVersion { var value = 0 }
    @ObservationIgnored private var coverVersions: [SongArtworkSource: CoverVersion] = [:]
    @ObservationIgnored private var artworkWorkers: [Task<Void, Never>] = []
    @ObservationIgnored private var artworkGeneration = 0
    @ObservationIgnored private var artworkForceRefresh = false
    @ObservationIgnored private var artworkDownloadsPaused = false
    @ObservationIgnored private var lastArtworkSweep = Date.distantPast
    @ObservationIgnored private var syncGeneration = 0
    @ObservationIgnored private var activeScope: LibraryScope = .live

    init() {
        let database: MusicDatabase
        do {
            database = try MusicDatabase()
        } catch {
            database = MusicDatabase.inMemory()
        }
        self.database = database
        artworkImages.countLimit = 300
        artworkImages.totalCostLimit = 48 * 1024 * 1024

        let router = ServiceRouter()
        let audioCache = AudioCache()
        self.router = router
        self.audioCache = audioCache
        let remoteSource: @Sendable (Song) async throws -> StreamSource = { song in
            let namespace = await audioCache.currentNamespace()
            let service = try await router.connectedService(namespace: namespace)
            return try await service.streamSource(for: song)
        }
        self.player = PlayerEngine(
            resolveSource: { song in
                try await audioCache.resolveSource(for: song, remote: remoteSource)
            },
            recoverLocalSource: { song, source in
                try await audioCache.invalidate(song: song, source: source)
                return try await audioCache.resolveSource(for: song, expectedNamespace: source.cacheNamespace,
                                                          remote: remoteSource)
            }
        )
    }

    // MARK: - Lifecycle

    func bootstrap() async {
        guard !didBootstrap else { return }
        didBootstrap = true
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didReceiveMemoryWarningNotification) {
                guard let self else { return }
                self.artworkImages.removeAllObjects()
                self.coverVersions.removeAll()
                self.artworkRevision += 1
            }
        }
        await router.setConnector { [weak self] namespace in
            guard let self else { throw CancellationError() }
            try await self.ensurePlaybackConnection(namespace: namespace)
        }

        if ProcessInfo.processInfo.arguments.contains("-reset") {
            let previous = preferencesStore.load()
            if let config = previous.config {
                credentials.deletePassword(account: config.account, host: config.host)
            }
            preferencesStore.clear()
            try? await database.reset()
            try? await audioCache.clear()
            activeScope = .live
        } else {
            try? await database.migrateLegacyJSONIfNeeded()
        }

        preferences = preferencesStore.load()
        artworkNamespace = preferences.config?.mediaCacheNamespace ?? "unconfigured"
        await audioCache.setNamespace(artworkNamespace)
        Task { await refreshArtworkCacheState() }
        appearance = preferences.appearance
        artistLayout = preferences.artistLayout
        onlineLyricsEnabled = preferences.onlineLyricsEnabled
        searchHistory = preferences.searchHistory
        audioCacheLimitBytes = preferences.audioCacheLimitBytes
        try? await audioCache.setLimit(preferences.audioCacheLimitBytes)
        await refreshAudioCacheState()

        player.onTrackChanged = { [weak self] song in
            self?.startLyricsLoad(for: song)
        }
        player.onPlaybackRecorded = { [weak self] event in
            guard let scope = self?.activeScope else { return }
            Task { @MainActor [weak self] in
                await self?.recordPlayback(event, scope: scope)
            }
        }
        player.onSourceResolved = { [weak self] song, source in
            guard let self, !source.url.isFileURL else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                _ = try? await self.audioCache.store(song: song, source: source)
                await self.refreshAudioCacheState()
            }
        }
        player.onPrefetchRequested = { [weak self] song in
            self?.prefetchNextTrack(song)
        }
        player.onSnapshotChanged = { [weak self] snapshot in
            guard let self else { return }
            let namespace = self.artworkNamespace
            Task {
                if let snapshot {
                    try? await self.playbackStateStore.save(snapshot, namespace: namespace)
                } else {
                    try? await self.playbackStateStore.remove(namespace: namespace)
                }
            }
        }

        let controller = NowPlayingController(player: player) { [weak self] song in
            await self?.lockScreenArtwork(for: song)
        }
        nowPlaying = controller
        controller.activate()
        await restorePlaybackState(namespace: artworkNamespace)

        let startupGeneration = syncGeneration
        if preferences.config != nil, !preferences.demoEnabled,
           !ProcessInfo.processInfo.arguments.contains("-demo"),
           let cached = try? await database.loadLibrary() {
            guard startupGeneration == syncGeneration else { return }
            library = cached
        }
        await loadLocalState()
        guard startupGeneration == syncGeneration else { return }

        if ProcessInfo.processInfo.arguments.contains("-demo") {
            await startDemo()
            handlePreviewArguments()
            return
        }
        if preferences.demoEnabled {
            await startDemo()
            return
        }

        if let config = preferences.config, preferences.rememberPassword {
            let stored = (try? credentials.loadPassword(account: config.account, host: config.host)) ?? nil
            if stored != nil {
                Task {
                    do {
                        try await ensurePlaybackConnection(namespace: config.mediaCacheNamespace)
                    } catch {
                        syncError = error.localizedDescription
                    }
                }
                return
            }
        }

        connection = .unconfigured
        if !preferences.hasCompletedOnboarding {
            showOnboarding = true
        } else if preferences.config != nil, library.songs.isEmpty {
            // A server is saved but the password was not (or could not be read).
            showLogin = true
        }
    }

    /// QA / screenshot helper: `-favorites` selects the favorites tab,
    /// `-autoplay` starts a demo track, and `-openPlayer` opens the full player.
    private func handlePreviewArguments() {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-favorites") {
            selectedTab = .favorites
        }
        guard arguments.contains("-autoplay"), !library.songs.isEmpty else { return }
        let song = library.songs.first { $0.id == "demo-7" } ?? library.songs[0]
        play(song, context: library.songs)
        if arguments.contains("-openPlayer") {
            showPlayer = true
        }
    }

    func refresh() async {
        playlistWriteDeniedNamespace = nil
        if connection.isDemo {
            await loadLocalState()
            return
        }
        await syncLibrary()
    }

    // MARK: - Connection

    private func ensurePlaybackConnection(namespace: String) async throws {
        guard namespace == artworkNamespace else { throw CancellationError() }
        if await router.current(namespace: namespace) != nil { return }
        if let connectionTask {
            try await connectionTask.value
            return
        }
        guard let config = preferences.config else {
            showLogin = true
            throw SynologyError.invalidConfiguration(String(localized: "Configure your NAS sign-in details first."))
        }
        guard preferences.rememberPassword,
              let password = try credentials.loadPassword(account: config.account, host: config.host) else {
            showLogin = true
            throw SynologyError.invalidConfiguration(String(localized: "NAS password not saved. Sign in to play."))
        }
        try await connect(config: config, password: password, otpCode: nil,
                          rememberPassword: true, background: true)
    }

    func connect(
        config: ServerConfiguration,
        password: String,
        otpCode: String?,
        rememberPassword: Bool,
        background: Bool = false
    ) async throws {
        connectionTask?.cancel()
        let task = Task {
            try await performConnect(config: config, password: password, otpCode: otpCode,
                                     rememberPassword: rememberPassword, background: background)
        }
        connectionTask = task
        do {
            try await task.value
        } catch {
            if !task.isCancelled { connectionTask = nil }
            throw error
        }
        try Task.checkCancellation()
        guard !task.isCancelled else { throw CancellationError() }
        connectionTask = nil
        if background {
            Task { await syncLibrary() }
        } else {
            await syncLibrary()
        }
    }

    private func performConnect(
        config: ServerConfiguration,
        password: String,
        otpCode: String?,
        rememberPassword: Bool,
        background: Bool = false
    ) async throws {
        try Task.checkCancellation()
        let wasDemo = connection.isDemo
        let sameLibrary = !wasDemo && preferences.config?.mediaCacheNamespace == config.mediaCacheNamespace
        stopFavoriteAudioCaching()
        stopArtworkWork()
        syncGeneration += 1
        isSyncing = false
        let generation = syncGeneration
        connection = .connecting
        syncError = nil
        syncProgress = String(localized: "Signing in…")

        let client = SynologyClient()
        do {
            _ = try await client.connect(
                configuration: config,
                password: password,
                otpCode: otpCode
            )

            guard !Task.isCancelled, generation == syncGeneration else {
                await client.disconnect()
                throw CancellationError()
            }
            if !sameLibrary {
                nextTrackPrefetchTask?.cancel()
                restoredPlaybackNamespace = nil
                player.stopAndClear(discardSnapshot: false)
                nowPlaying?.clear()
                library = .empty
                playlistSongsCache = [:]
                try? await database.clearLibraryCache()
            }
            artworkNamespace = config.mediaCacheNamespace
            await audioCache.setNamespace(artworkNamespace)
            await refreshAudioCacheState()
            if !sameLibrary { Task { await refreshArtworkCacheState() } }
            guard !Task.isCancelled, generation == syncGeneration else {
                await client.disconnect()
                throw CancellationError()
            }
            artworkImages.removeAllObjects()
            artworkRevision += 1
            self.client = client
            playlistWriteDeniedNamespace = nil
            let service = LiveMusicService(client: client)
            await router.set(service, namespace: artworkNamespace)

            preferences.config = config
            preferences.rememberPassword = rememberPassword
            preferences.demoEnabled = false
            preferences.hasCompletedOnboarding = true
            savePreferences()

            if rememberPassword {
                try? credentials.savePassword(password, account: config.account, host: config.host)
            } else {
                credentials.deletePassword(account: config.account, host: config.host)
            }

            connection = .connected(nickname: config.displayName ?? config.account, server: config.displayAddress)
            activeScope = .live
            await loadLocalState()
            await restorePlaybackState(namespace: artworkNamespace)
            guard !Task.isCancelled, generation == syncGeneration else { throw CancellationError() }
            showOnboarding = false
            showLogin = false
            if !background { showToast(String(localized: "Connected to \(config.host)"), icon: "wifi") }
        } catch {
            guard !Task.isCancelled, generation == syncGeneration else { throw error }
            await router.set(wasDemo ? DemoMusicService() : nil, namespace: wasDemo ? "demo" : nil)
            Task { await client.disconnect() }
            self.client = nil
            isSyncing = false
            syncProgress = ""
            connection = wasDemo ? .demo : .failed(message: error.localizedDescription)
            throw error
        }
    }

    func signOut() async {
        connectionTask?.cancel()
        connectionTask = nil
        stopFavoriteAudioCaching()
        stopArtworkWork()
        syncGeneration += 1
        isSyncing = false
        syncProgress = ""
        nextTrackPrefetchTask?.cancel()
        restoredPlaybackNamespace = nil
        player.stopAndClear(discardSnapshot: false)
        nowPlaying?.clear()
        if let client {
            await client.disconnect()
        }
        client = nil
        await router.set(nil)
        try? await database.clearLibraryCache()
        activeScope = .live
        if let config = preferences.config {
            credentials.deletePassword(account: config.account, host: config.host)
        }
        preferences.config = nil
        preferences.demoEnabled = false
        preferences.hasCompletedOnboarding = true
        savePreferences()
        library = .empty
        favorites = []
        favoriteIDs = []
        recentSongs = []
        homeListening = HomeListening()
        lastPlayedAt = nil
        localPlaylists = []
        syncedPlaylistIDs = []
        currentLyrics = nil
        lyricsSource = nil
        playlistSongsCache = [:]
        artworkImages.removeAllObjects()
        artworkRevision += 1
        serverDescription = nil
        artworkNamespace = "unconfigured"
        artworkCacheTotal = 0
        artworkCacheFailures = 0
        artworkCacheError = nil
        await audioCache.setNamespace(artworkNamespace)
        await refreshAudioCacheState()
        await refreshArtworkCacheState()
        connection = .unconfigured
        showLogin = true
    }

    func startDemo() async {
        connectionTask?.cancel()
        connectionTask = nil
        stopFavoriteAudioCaching()
        stopArtworkWork()
        syncGeneration += 1
        isSyncing = false
        syncProgress = ""
        nextTrackPrefetchTask?.cancel()
        restoredPlaybackNamespace = nil
        player.stopAndClear(discardSnapshot: false)
        nowPlaying?.clear()
        if let client {
            Task { await client.disconnect() }
        }
        client = nil
        await router.set(DemoMusicService(), namespace: "demo")

        preferences.demoEnabled = true
        preferences.hasCompletedOnboarding = true
        savePreferences()

        artworkNamespace = "demo"
        artworkCacheTotal = 0
        artworkCacheFailures = 0
        artworkCacheError = nil
        await audioCache.setNamespace(artworkNamespace)
        await refreshAudioCacheState()
        await refreshArtworkCacheState()
        connection = .demo
        activeScope = .demo
        library = DemoContent.library
        localPlaylists = []
        syncedPlaylistIDs = []
        playlistSongsCache = [:]
        playlistLoadingIDs = []
        artworkImages.removeAllObjects()
        artworkRevision += 1
        serverDescription = String(localized: "Local Demo · Original Synthesized Audio")
        isSyncing = false
        syncProgress = ""
        syncError = nil
        showOnboarding = false
        showLogin = false
        showPlayer = false
        await restorePlaybackState(namespace: artworkNamespace)

        let demoSeedCompleted = await database.demoSeedCompleted()
        if !demoSeedCompleted {
            let demoFavorites = (try? await database.favorites(scope: .demo)) ?? []
            let demoRecent = (try? await database.recent(limit: 1, scope: .demo)) ?? []
            if demoFavorites.isEmpty && demoRecent.isEmpty {
                await seedDemoUserData()
            }
            try? await database.markDemoSeedCompleted()
        }
        await loadLocalState()
    }

    func openLogin() {
        showLogin = true
    }

    func completeOnboarding() {
        preferences.hasCompletedOnboarding = true
        savePreferences()
        showOnboarding = false
    }

    // MARK: - Library syncing

    func syncLibrary(forceArtworkRefresh: Bool = false) async {
        guard !isSyncing else { return }
        let generation = syncGeneration
        guard let service = await router.current(namespace: artworkNamespace),
              generation == syncGeneration, !isSyncing else { return }
        if service.isDemo {
            library = DemoContent.library
            return
        }

        isSyncing = true
        syncError = nil
        defer {
            if generation == syncGeneration {
                isSyncing = false
                syncProgress = ""
            }
        }

        do {
            var songs: [Song] = []
            var seen = Set<String>()
            var offset = 0
            var total = 0
            var stagnantRounds = 0
            var finishedPaging = false
            let namespace = artworkNamespace

            for _ in 0..<200 {
                let page = try await service.fetchSongsPage(offset: offset, limit: 500)
                guard generation == syncGeneration else { return }
                total = max(total, page.total)
                let countBefore = songs.count
                for song in page.songs where seen.insert(song.id).inserted {
                    songs.append(song)
                }
                if total > 0 {
                    syncProgress = String(localized: "Syncing songs \(min(songs.count, total))/\(total)")
                } else {
                    syncProgress = String(localized: "Synced \(songs.count) songs")
                }
                if page.songs.isEmpty {
                    finishedPaging = songs.count >= total
                    break
                }
                if songs.count == countBefore {
                    stagnantRounds += 1
                    if stagnantRounds >= 2 { break }
                } else {
                    stagnantRounds = 0
                }
                offset += page.songs.count
                if songs.count >= 50_000 { break }
            }

            var playlists: [Playlist] = []
            var playlistsLoaded = false
            do {
                playlists = try await service.fetchPlaylists()
                playlistsLoaded = true
            } catch {
                guard generation == syncGeneration else { return }
                syncError = String(localized: "Songs synced, but failed to load playlist: \(error.localizedDescription)")
            }
            if !playlistsLoaded,
               let cached = (try? await database.loadLibrary()) ?? nil {
                // Do not wipe a usable playlist cache just because this one
                // request failed.
                playlists = cached.playlists
            }

            guard generation == syncGeneration else { return }
            let refreshedLibrary = await Task.detached(priority: .utility) { [songs, playlists, previous = library] in
                var updated = MusicLibrary(songs: songs, playlists: playlists, syncedAt: Date())
                updated.fillMissingAddedDates(previous: previous)
                return updated
            }.value
            guard generation == syncGeneration else { return }
            do {
                try await database.saveLibrary(
                    refreshedLibrary, playlistRepairSource: finishedPaging ? (namespace, songs) : nil
                )
                guard generation == syncGeneration else { return }
            } catch {
                guard generation == syncGeneration else { return }
                syncError = String(localized: "Failed to write to the local database: \(error.localizedDescription)")
                return
            }
            library = refreshedLibrary
            if finishedPaging { verifiedLibrarySongIDs = seen }
            playlistSongsCache = [:]
            await synchronizeLocalPlaylists()
            guard generation == syncGeneration else { return }
            let description = await service.serverDescription()
            guard generation == syncGeneration else { return }
            serverDescription = description
            await loadLocalState()
            await summaryTask?.value
            guard generation == syncGeneration else { return }
            scheduleLibraryArtwork(force: forceArtworkRefresh)
        } catch {
            guard generation == syncGeneration else { return }
            syncError = error.localizedDescription
            if let synologyError = error as? SynologyError,
               case .sessionExpired = synologyError {
                connection = .failed(message: error.localizedDescription)
                showToast(String(localized: "Session expired. Please reconnect to the NAS."), icon: "exclamationmark.triangle.fill")
            }
        }
    }

    private func loadLocalState() async {
        stopFavoriteAudioCaching()
        let generation = syncGeneration
        let scope = activeScope
        let namespace = artworkNamespace
        do {
            let remoteIDs = try await database.localPlaylistRemoteIDs(scope: scope, namespace: namespace)
            let loadedFavorites = try await database.favorites(scope: scope)
            let loadedRecent = try await database.recent(limit: 30, scope: scope)
            let loadedLastPlayedAt = try await database.lastPlayedAt(scope: scope)
            let loadedPlaylists = try await database.localPlaylists(scope: scope)
            let listening = try? await database.homeListening(scope: scope)
            let loadedFavoriteIDs = Set(loadedFavorites.map(\.id))
            guard generation == syncGeneration, namespace == artworkNamespace else { return }
            syncedPlaylistIDs = remoteIDs
            favorites = loadedFavorites
            favoriteIDs = loadedFavoriteIDs
            recentSongs = loadedRecent
            homeListening = listening ?? HomeListening()
            lastPlayedAt = loadedLastPlayedAt
            localPlaylists = loadedPlaylists
            scheduleFavoriteAudioCaching(loadedFavorites, generation: generation, namespace: namespace)
        } catch {
            guard generation == syncGeneration, namespace == artworkNamespace else { return }
            favorites = []
            favoriteIDs = []
            recentSongs = []
            homeListening = HomeListening()
            lastPlayedAt = nil
            localPlaylists = []
            syncedPlaylistIDs = []
            stopFavoriteAudioCaching()
        }
    }

    private func scheduleFavoriteAudioCaching(
        _ songs: [Song],
        generation: Int,
        namespace: String
    ) {
        stopFavoriteAudioCaching()
        guard !songs.isEmpty, audioCacheLimitBytes > 0, networkConnectivity.isWiFi else { return }
        let epoch = favoriteAudioCacheEpoch

        favoriteAudioCacheTask = Task { @MainActor [weak self] in
            guard let self,
                  let service = await self.router.current(namespace: namespace),
                  !service.isDemo else { return }

            for song in songs.reversed() {
                do {
                    try Task.checkCancellation()
                    guard generation == self.syncGeneration,
                          namespace == self.artworkNamespace,
                          epoch == self.favoriteAudioCacheEpoch else { return }
                    let source = try await self.audioCache.resolveSource(
                        for: song,
                        expectedNamespace: namespace,
                        isPrefetch: true,
                        remote: { song in try await service.streamSource(for: song) }
                    )
                    if !source.url.isFileURL {
                        _ = try await self.audioCache.store(song: song, source: source, isPrefetch: true)
                    }
                } catch is CancellationError {
                    return
                } catch {
                    continue
                }
            }

            guard generation == self.syncGeneration,
                  namespace == self.artworkNamespace,
                  epoch == self.favoriteAudioCacheEpoch else { return }
            await self.refreshAudioCacheState()
        }
    }

    private func stopFavoriteAudioCaching() {
        favoriteAudioCacheEpoch += 1
        favoriteAudioCacheTask?.cancel()
        favoriteAudioCacheTask = nil
    }

    private func prefetchNextTrack(_ song: Song?) {
        nextTrackPrefetchTask?.cancel()
        guard let song, networkConnectivity.isWiFi, audioCacheLimitBytes > 0 else { return }
        let namespace = artworkNamespace
        nextTrackPrefetchTask = Task { @MainActor [weak self] in
            guard let self,
                  let service = await self.router.current(namespace: namespace),
                  !service.isDemo else { return }
            do {
                let source = try await self.audioCache.resolveSource(
                    for: song,
                    expectedNamespace: namespace,
                    isPrefetch: true,
                    remote: { song in try await service.streamSource(for: song) }
                )
                guard !Task.isCancelled, namespace == self.artworkNamespace else { return }
                if !source.url.isFileURL {
                    _ = try await self.audioCache.store(song: song, source: source, isPrefetch: true)
                }
                await self.refreshAudioCacheState()
            } catch {
                // Prefetch is opportunistic and must never interrupt playback.
            }
        }
    }

    private func restorePlaybackState(namespace: String) async {
        guard namespace != "unconfigured", restoredPlaybackNamespace != namespace else { return }
        let generation = syncGeneration
        guard let snapshot = try? await playbackStateStore.load(namespace: namespace),
              namespace == artworkNamespace, generation == syncGeneration,
              player.currentSong == nil else { return }
        restoredPlaybackNamespace = namespace
        player.restore(snapshot)
    }

    private func seedDemoUserData() async {
        let existingFavorites = (try? await database.favorites(scope: .demo)) ?? []
        if existingFavorites.isEmpty {
            for id in DemoContent.initialFavoriteIDs.reversed() {
                if let song = DemoContent.song(id: id) {
                    _ = try? await database.toggleFavorite(song, scope: .demo)
                }
            }
        }
        let existingRecent = (try? await database.recent(limit: 1, scope: .demo)) ?? []
        if existingRecent.isEmpty {
            for id in DemoContent.initialRecentIDs.reversed() {
                if let song = DemoContent.song(id: id) {
                    try? await database.recordPlay(song, scope: .demo)
                }
            }
        }
    }

    // MARK: - Playback

    func play(_ song: Song, context: [Song]? = nil, origin: PlayOrigin = .init(.library)) {
        if let context, !context.isEmpty,
           let index = context.firstIndex(where: { $0.id == song.id }) {
            player.play(songs: context, startingAt: index, origin: origin)
        } else if let index = library.songs.firstIndex(where: { $0.id == song.id }), (context?.isEmpty ?? true) {
            player.play(songs: library.songs, startingAt: index, origin: origin)
        } else {
            player.play(songs: [song], startingAt: 0, origin: origin)
        }
    }

    func playAll(_ songs: [Song], shuffled: Bool = false, origin: PlayOrigin = .init(.library)) {
        guard !songs.isEmpty else {
            showToast(String(localized: "No songs here yet"), icon: "music.note")
            return
        }
        if shuffled {
            player.playShuffled(songs, origin: origin)
        } else {
            player.play(songs: songs, startingAt: 0, origin: origin)
        }
    }

    func playHomeMix(daily: Bool) {
        mixTask?.cancel()
        let songs = library.songs
        guard !songs.isEmpty else { playAll([]); return }
        let history = homeListening
        let recent = recentSongs
        let favorites = favoriteIDs
        let namespace = artworkNamespace
        let key = "dailyMix." + namespace
        let today = Calendar.current.startOfDay(for: Date())
        let defaults = UserDefaults.standard
        let ids = defaults.object(forKey: key + ".day") as? Date == today
            ? defaults.stringArray(forKey: key) ?? [] : []
        let queue = player.queue
        mixTask = Task {
            let tracks = await Task.detached(priority: .userInitiated) {
                guard daily else { return DailyMix.roam(from: songs, recent: recent) }
                if ids.count == min(30, songs.count) {
                    let wanted = Set(ids)
                    let matches = Dictionary(songs.filter { wanted.contains($0.id) }.map { ($0.id, $0) },
                                             uniquingKeysWith: { first, _ in first })
                    if matches.count == ids.count { return ids.compactMap { matches[$0] } }
                }
                return DailyMix.songs(from: songs, date: today, history: history, favorites: favorites)
            }.value
            guard !Task.isCancelled, namespace == artworkNamespace, queue == player.queue else { return }
            if daily {
                defaults.set(tracks.map(\.id), forKey: key)
                defaults.set(today, forKey: key + ".day")
            }
            player.play(songs: tracks, startingAt: 0, shuffle: false, origin: .init(daily ? .dailyMix : .roam))
        }
    }

    func handleExternalPlaybackURL(_ url: URL) {
        guard url.scheme == "nanomusic", url.host == "play",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let command = components.queryItems?.first(where: { $0.name == "command" })?.value
        else { return }
        switch command {
        case PlaybackCommand.dailyMix.rawValue:
            playHomeMix(daily: true)
        case PlaybackCommand.favorites.rawValue:
            playAll(favorites, origin: .init(.favorites))
        case PlaybackCommand.roam.rawValue:
            playHomeMix(daily: false)
        case "playlist":
            let name = components.queryItems?.first(where: { $0.name == "playlist" })?.value ?? ""
            if let playlist = playlists.first(where: {
                $0.displayName.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            }) {
                playPlaylist(playlist)
            }
        default:
            break
        }
    }

    func playPlaylist(_ playlist: Playlist, shuffled: Bool = false) {
        Task {
            let tracks = await playlistSongs(for: playlist)
            let songs = tracks.filter { !needsPlaylistRelink($0, playlistID: playlist.isLocal ? playlist.id : nil) }
            guard !songs.isEmpty else {
                showToast(tracks.isEmpty ? String(localized: "This playlist has no songs yet") : String(localized: "Playlist songs need to be re-linked"), icon: "music.note")
                return
            }
            playAll(songs, shuffled: shuffled, origin: .init(.playlist, id: playlist.id))
        }
    }

    func needsPlaylistRelink(_ song: Song, playlistID: String?) -> Bool {
        guard let playlistID, let playlist = playlist(withID: playlistID), playlist.isLocal,
              let verifiedLibrarySongIDs else { return false }
        return !verifiedLibrarySongIDs.contains(song.id)
    }

    func playAlbum(_ album: Album, shuffled: Bool = false) {
        let songs = library.songs(inAlbum: album)
        playAll(songs, shuffled: shuffled, origin: .init(.album, id: album.id))
    }

    func playArtist(_ artist: Artist, shuffled: Bool = false) {
        let songs = library.songs(byArtist: artist)
        playAll(songs, shuffled: shuffled, origin: .init(.artist, id: artist.id))
    }

    func playlistSongs(for playlist: Playlist) async -> [Song] {
        if playlist.isFavorites {
            return favorites
        }
        if let cached = playlistSongsCache[playlist.id] {
            return cached
        }
        if playlist.isLocal {
            do {
                let songs = try await database.localPlaylistSongs(playlistID: playlist.id, scope: activeScope)
                playlistSongsCache[playlist.id] = songs
                return songs
            } catch {
                showToast(String(localized: "Failed to load playlist: \(error.localizedDescription)"), icon: "exclamationmark.triangle.fill")
                return []
            }
        }
        if playlistLoadingIDs.contains(playlist.id) {
            return []
        }
        playlistLoadingIDs.insert(playlist.id)
        defer { playlistLoadingIDs.remove(playlist.id) }

        if connection.isDemo {
            let songs = DemoContent.songs(in: playlist)
            playlistSongsCache[playlist.id] = songs
            return songs
        }

        guard let service = await router.current() else { return [] }
        do {
            let songs = try await service.fetchPlaylistSongs(id: playlist.id)
            playlistSongsCache[playlist.id] = songs
            try? await database.savePlaylistSongs(playlistID: playlist.id, songs: songs)
            if let index = library.playlists.firstIndex(where: { $0.id == playlist.id }) {
                library.playlists[index].songCount = songs.count
            }
            return songs
        } catch {
            let cached = (try? await database.playlistSongs(playlistID: playlist.id)) ?? []
            if !cached.isEmpty {
                playlistSongsCache[playlist.id] = cached
                showToast(String(localized: "Network unavailable. Loaded locally cached playlists."), icon: "wifi.slash")
                return cached
            }
            showToast(String(localized: "Failed to load playlist: \(error.localizedDescription)"), icon: "exclamationmark.triangle.fill")
            return []
        }
    }

    func albumSongs(_ album: Album) -> [Song] {
        library.songs(inAlbum: album)
    }

    func songs(inAlbum album: Album) -> [Song] {
        library.songs(inAlbum: album)
    }

    func artistSongs(_ artist: Artist) -> [Song] {
        library.songs(byArtist: artist)
    }

    func artistAlbums(_ artist: Artist) -> [Album] {
        summary.albums(for: artist, in: library)
    }

    func toggleFavorite(_ song: Song) async {
        let liked: Bool
        do {
            liked = try await database.toggleFavorite(song, scope: activeScope)
        } catch {
            showToast(String(localized: "Failed to save: \(error.localizedDescription)"), icon: "exclamationmark.triangle.fill")
            return
        }
        await loadLocalState()
        Haptics.success()
        showToast(
            liked ? String(localized: "Added to Favorites") : String(localized: "Removed from Favorites"),
            icon: liked ? "heart.fill" : "heart.slash"
        )
    }

    @discardableResult
    func createPlaylist(named rawName: String, songs: [Song] = []) async -> Playlist? {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            showToast(String(localized: "Enter a playlist name."), icon: "music.note.list")
            return nil
        }
        guard !localPlaylists.contains(where: {
            $0.displayName.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }) else {
            showToast(String(localized: "A playlist with that name already exists"), icon: "exclamationmark.circle")
            return nil
        }

        let generation = syncGeneration
        do {
            let playlist = try await database.createLocalPlaylist(
                named: name, songs: songs, scope: activeScope,
                namespace: activeScope == .demo ? nil : preferences.config?.mediaCacheNamespace
            )
            guard generation == syncGeneration else { return playlist }
            localPlaylists.insert(playlist, at: 0)
            Haptics.success()
            showToast(String(localized: "Created playlist “\(playlist.displayName)”"), icon: "music.note.list")
            await synchronizeLocalPlaylists(notifyFailure: true)
            return playlist
        } catch {
            showToast(String(localized: "Failed to create playlist: \(error.localizedDescription)"), icon: "exclamationmark.triangle.fill")
            return nil
        }
    }

    func renamePlaylist(_ playlist: Playlist, to rawName: String) async {
        guard playlist.isEditable else {
            showToast(String(localized: "Edit Audio Station playlists in Synology"), icon: "lock.fill")
            return
        }
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            showToast(String(localized: "Playlist name cannot be empty"), icon: "music.note.list")
            return
        }

        if !playlist.isLocal {
            await renameRemotePlaylist(playlist, to: name)
            return
        }

        let generation = syncGeneration
        do {
            try await database.renameLocalPlaylist(id: playlist.id, name: name, scope: activeScope)
            guard generation == syncGeneration else { return }
            if let index = localPlaylists.firstIndex(where: { $0.id == playlist.id }) {
                localPlaylists[index].name = name
                localPlaylists[index].updatedAt = Date()
            }
            showToast(String(localized: "Playlist renamed"), icon: "pencil")
            await synchronizeLocalPlaylists(notifyFailure: true)
        } catch {
            showToast(String(localized: "Rename failed: \(error.localizedDescription)"), icon: "exclamationmark.triangle.fill")
        }
    }

    /// 重命名 Audio Station 歌单。先取到当前歌曲列表，再用 rename + updatesongs 整体写回。
    private func renameRemotePlaylist(_ playlist: Playlist, to name: String) async {
        guard let service = await router.current() else { return }
        let songs: [Song]
        do {
            songs = try await service.fetchPlaylistSongs(id: playlist.id)
            playlistSongsCache[playlist.id] = songs
        } catch {
            showToast(String(localized: "Rename failed: \(error.localizedDescription)"), icon: "exclamationmark.triangle.fill")
            return
        }
        do {
            try await service.replacePlaylist(id: playlist.id, named: name, songIDs: songs.map(\.id))
            if let index = library.playlists.firstIndex(where: { $0.id == playlist.id }) {
                library.playlists[index].name = name
            }
            try? await database.saveLibrary(library)
            showToast(String(localized: "Playlist renamed"), icon: "pencil")
        } catch {
            showToast(String(localized: "Rename failed: \(error.localizedDescription)"), icon: "exclamationmark.triangle.fill")
        }
    }

    @discardableResult
    func deletePlaylist(_ playlist: Playlist) async -> Bool {
        guard playlist.isEditable else {
            showToast(String(localized: "Delete Audio Station playlists in Synology"), icon: "lock.fill")
            return false
        }

        if !playlist.isLocal {
            guard let service = await router.current() else { return false }
            do {
                try await service.deletePlaylist(id: playlist.id)
                library.playlists.removeAll { $0.id == playlist.id }
                playlistSongsCache.removeValue(forKey: playlist.id)
                try? await database.saveLibrary(library)
                showToast(String(localized: "Deleted “\(playlist.displayName)”"), icon: "trash")
                return true
            } catch {
                showToast(String(localized: "Failed to delete playlist: \(error.localizedDescription)"), icon: "exclamationmark.triangle.fill")
                return false
            }
        }

        let generation = syncGeneration
        do {
            try await database.deleteLocalPlaylist(id: playlist.id, scope: activeScope)
            guard generation == syncGeneration else { return true }
            localPlaylists.removeAll { $0.id == playlist.id }
            playlistSongsCache.removeValue(forKey: playlist.id)
            showToast(String(localized: "Deleted “\(playlist.displayName)”"), icon: "trash")
            await synchronizeLocalPlaylists(notifyFailure: true)
            return true
        } catch {
            showToast(String(localized: "Failed to delete playlist: \(error.localizedDescription)"), icon: "exclamationmark.triangle.fill")
            return false
        }
    }

    @discardableResult
    func add(_ song: Song, to playlist: Playlist) async -> Bool {
        guard playlist.isEditable else {
            showToast(String(localized: "Audio Station playlists are read-only; add songs in Synology"), icon: "lock.fill")
            return false
        }
        if playlistSongsCache[playlist.id]?.contains(where: { $0.id == song.id }) == true {
            showToast(String(localized: "This song is already in the playlist"), icon: "checkmark.circle")
            return false
        }

        if !playlist.isLocal {
            guard let service = await router.current() else { return false }
            let currentSongs: [Song]
            do {
                currentSongs = try await service.fetchPlaylistSongs(id: playlist.id)
            } catch {
                showToast(String(localized: "Failed to add songs: \(error.localizedDescription)"), icon: "exclamationmark.triangle.fill")
                return false
            }
            guard !currentSongs.contains(where: { $0.id == song.id }) else {
                showToast(String(localized: "This song is already in the playlist"), icon: "checkmark.circle")
                return false
            }
            let updatedSongs = currentSongs + [song]
            do {
                try await service.updatePlaylistSongs(id: playlist.id, songIDs: updatedSongs.map(\.id))
                playlistSongsCache[playlist.id] = updatedSongs
                if let index = library.playlists.firstIndex(where: { $0.id == playlist.id }) {
                    library.playlists[index].songCount = updatedSongs.count
                }
                try? await database.saveLibrary(library)
                try? await database.savePlaylistSongs(playlistID: playlist.id, songs: updatedSongs)
                showToast(String(localized: "Added to “\(playlist.displayName)”"), icon: "text.badge.plus")
                return true
            } catch {
                showToast(String(localized: "Failed to add songs: \(error.localizedDescription)"), icon: "exclamationmark.triangle.fill")
                return false
            }
        }

        let generation = syncGeneration
        do {
            let inserted = try await database.addSong(
                song,
                toLocalPlaylist: playlist.id,
                scope: activeScope
            )
            guard generation == syncGeneration else { return inserted }
            guard inserted else {
                showToast(String(localized: "This song is already in the playlist"), icon: "checkmark.circle")
                return false
            }
            if var cached = playlistSongsCache[playlist.id] {
                cached.append(song)
                playlistSongsCache[playlist.id] = cached
            } else {
                let loadedSongs = try await database.localPlaylistSongs(
                    playlistID: playlist.id,
                    scope: activeScope
                )
                guard generation == syncGeneration else { return true }
                playlistSongsCache[playlist.id] = loadedSongs
            }
            await refreshLocalPlaylistMetadata()
            guard generation == syncGeneration else { return true }
            showToast(String(localized: "Added to “\(playlist.displayName)”"), icon: "text.badge.plus")
            await synchronizeLocalPlaylists(notifyFailure: true)
            return true
        } catch {
            showToast(String(localized: "Failed to add songs: \(error.localizedDescription)"), icon: "exclamationmark.triangle.fill")
            return false
        }
    }

    @discardableResult
    func remove(_ song: Song, from playlist: Playlist) async -> Bool {
        guard playlist.isEditable else {
            showToast(String(localized: "Audio Station playlists are read-only"), icon: "lock.fill")
            return false
        }

        if !playlist.isLocal {
            guard let service = await router.current() else { return false }
            let currentSongs: [Song]
            do {
                currentSongs = try await service.fetchPlaylistSongs(id: playlist.id)
            } catch {
                showToast(String(localized: "Couldn't remove song: \(error.localizedDescription)"), icon: "exclamationmark.triangle.fill")
                return false
            }
            let updatedSongs = currentSongs.filter { $0.id != song.id }
            guard updatedSongs.count != currentSongs.count else { return false }
            do {
                try await service.updatePlaylistSongs(id: playlist.id, songIDs: updatedSongs.map(\.id))
                playlistSongsCache[playlist.id] = updatedSongs
                if let index = library.playlists.firstIndex(where: { $0.id == playlist.id }) {
                    library.playlists[index].songCount = updatedSongs.count
                }
                try? await database.saveLibrary(library)
                try? await database.savePlaylistSongs(playlistID: playlist.id, songs: updatedSongs)
                showToast(String(localized: "Removed from Playlist"), icon: "minus.circle")
                return true
            } catch {
                showToast(String(localized: "Couldn't remove song: \(error.localizedDescription)"), icon: "exclamationmark.triangle.fill")
                return false
            }
        }

        let generation = syncGeneration
        do {
            let removed = try await database.removeSong(
                song,
                fromLocalPlaylist: playlist.id,
                scope: activeScope
            )
            guard generation == syncGeneration else { return removed }
            guard removed else { return false }
            if let cached = playlistSongsCache[playlist.id] {
                playlistSongsCache[playlist.id] = cached.filter { $0.id != song.id }
            }
            await refreshLocalPlaylistMetadata()
            guard generation == syncGeneration else { return true }
            showToast(String(localized: "Removed from Playlist"), icon: "minus.circle")
            await synchronizeLocalPlaylists(notifyFailure: true)
            return true
        } catch {
            showToast(String(localized: "Couldn't remove song: \(error.localizedDescription)"), icon: "exclamationmark.triangle.fill")
            return false
        }
    }

    private func synchronizeLocalPlaylists(notifyFailure: Bool = false) async {
        guard activeScope != .demo, connection.isConnected else { return }
        let generation = syncGeneration
        let namespace = artworkNamespace
        let scope = activeScope
        if playlistWriteDeniedNamespace == namespace {
            if notifyFailure {
                showToast(String(localized: "The current account doesn't have permission to write playlists, so this was saved on this device only"), icon: "internaldrive")
            }
            return
        }
        guard let service = await router.current(namespace: namespace), !service.isDemo else { return }
        do {
            let remoteIDs = try await database.synchronizeLocalPlaylists(
                using: service, scope: scope, namespace: namespace
            )
            guard generation == syncGeneration else { return }
            syncedPlaylistIDs = remoteIDs
        } catch {
            guard generation == syncGeneration else { return }
            let remoteIDs = (try? await database.localPlaylistRemoteIDs(scope: scope, namespace: namespace)) ?? []
            guard generation == syncGeneration else { return }
            syncedPlaylistIDs = remoteIDs
            if let synologyError = error as? SynologyError, synologyError == .playlistWritePermissionDenied {
                playlistWriteDeniedNamespace = namespace
                let message = String(localized: "The current account doesn't have permission to write playlists, so this was saved on this device only")
                syncError = message
                if notifyFailure {
                    showToast(message, icon: "internaldrive")
                }
                return
            }
            syncError = String(localized: "The playlist was saved on this device, but Synology sync failed: \(error.localizedDescription)")
            if notifyFailure {
                showToast(String(localized: "Saved on this device; sync will be retried on the next connection or refresh"), icon: "exclamationmark.triangle.fill")
            }
        }
    }

    private func refreshLocalPlaylistMetadata() async {
        let generation = syncGeneration
        if let refreshed = try? await database.localPlaylists(scope: activeScope), generation == syncGeneration {
            localPlaylists = refreshed
            if let listening = try? await database.homeListening(scope: activeScope), generation == syncGeneration {
                homeListening = listening
            }
        }
    }

    func isFavorite(_ song: Song) -> Bool {
        favoriteIDs.contains(song.id)
    }

    func toggleFavoriteForCurrent() async {
        guard let song = player.currentSong else { return }
        await toggleFavorite(song)
    }

    func playNext(_ song: Song) {
        if player.currentSong == nil {
            play(song)
            return
        }
        player.addToQueue([song], playNext: true)
        showToast(String(localized: "Set to play next"), icon: "text.line.first.and.arrowtriangle.forward")
    }

    func removeFromQueue(_ song: Song) {
        player.removeFromQueue(songID: song.id)
    }

    func playerDidChange() {
        nowPlaying?.refresh()
    }

    func persistPlaybackState() {
        guard player.currentSong != nil else { return }
        let snapshot = player.snapshot()
        let namespace = artworkNamespace
        Task {
            try? await playbackStateStore.save(snapshot, namespace: namespace)
        }
    }

    /// Resolves all local candidates before allowing any remote work.
    func artworkVersion(for song: Song?) -> Int {
        version(of: song?.artworkSources ?? [])
    }

    func artistVersion(for artist: Artist) -> Int {
        version(of: artistSources(artist))
    }

    private func version(of sources: [SongArtworkSource]) -> Int {
        sources.reduce(artworkRevision) { sum, source in
            if coverVersions[source] == nil { coverVersions[source] = CoverVersion() }
            return sum + (coverVersions[source]?.value ?? 0)
        }
    }

    func artworkImage(for song: Song, pixels: Int = 1024) async -> UIImage? {
        await localArtwork(sources: song.artworkSources, pixels: pixels,
                           priority: song.id == player.currentSong?.id ? .playing : .visible)
    }

    private func artistSources(_ artist: Artist) -> [SongArtworkSource] {
        var sources: [SongArtworkSource] = [.artist(name: artist.name)]
        if let song = song(id: artist.coverSongID ?? "") ?? artistSongs(artist).first {
            sources.append(contentsOf: song.artworkSources)
        }
        return sources
    }

    func artistImage(for artist: Artist, pixels: Int) async -> UIImage? {
        await localArtwork(sources: artistSources(artist), pixels: pixels, priority: .visible)
    }

    private func localArtwork(sources: [SongArtworkSource], pixels: Int, priority: ArtworkQueue.Priority) async -> UIImage? {
        guard !connection.isDemo else { return nil }
        let namespace = artworkNamespace
        enqueueArtwork(sources, priority: priority)
        for source in sources {
            let key = ArtworkCache.Key(namespace: namespace, source: source)
            guard let url = await artworkCache.localURL(for: key) else { continue }
            guard namespace == artworkNamespace, !Task.isCancelled else { return nil }
            let cacheKey = "\(url.absoluteString)#\(pixels)" as NSString
            if let image = artworkImages.object(forKey: cacheKey) { return image }
            let decoded = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let file = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let bitmap = CGImageSourceCreateThumbnailAtIndex(file, 0, [
                          kCGImageSourceCreateThumbnailFromImageAlways: true,
                          kCGImageSourceCreateThumbnailWithTransform: true,
                          kCGImageSourceShouldCacheImmediately: true,
                          kCGImageSourceThumbnailMaxPixelSize: pixels
                      ] as CFDictionary) else { return nil }
                return UIImage(cgImage: bitmap)
            }.value
            guard namespace == artworkNamespace, !Task.isCancelled else { return nil }
            if let decoded, let bitmap = decoded.cgImage {
                artworkImages.setObject(decoded, forKey: cacheKey, cost: bitmap.bytesPerRow * bitmap.height)
                return decoded
            }
        }
        return nil
    }

    func lockScreenArtwork(for song: Song) async -> UIImage? {
        await artworkImage(for: song) ?? ArtworkRenderer.appIcon
    }

    private func stopArtworkWork() {
        artworkGeneration += 1
        artworkWorkers.forEach { $0.cancel() }
        artworkWorkers = []
        artworkQueue = ArtworkQueue()
        isCachingArtwork = false
    }

    func refreshArtworkIfNeeded() {
        guard connection.isConnected, !isCachingArtwork, !artworkDownloadsPaused,
              Date().timeIntervalSince(lastArtworkSweep) >= 24 * 60 * 60 else { return }
        scheduleLibraryArtwork(force: false)
    }

    func scheduleLibraryArtwork(force: Bool) {
        stopArtworkWork()
        lastArtworkSweep = Date()
        artworkForceRefresh = force
        artworkDownloadsPaused = false
        artworkCacheFailures = 0
        artworkCacheError = nil
        let sources = summary.artworkSources
        artworkCacheTotal = sources.count
        if let current = player.currentSong {
            enqueueArtwork(current.artworkSources, priority: .playing)
        }
        let generation = artworkGeneration
        Task {
            for start in stride(from: 0, to: sources.count, by: 256) {
                guard generation == artworkGeneration, artworkCacheError == nil else { return }
                enqueueArtwork(Array(sources[start...].prefix(256)), priority: .background)
                await Task.yield()
            }
        }
    }

    private func enqueueArtwork(_ sources: [SongArtworkSource], priority: ArtworkQueue.Priority) {
        guard connection.isConnected, client != nil, !artworkDownloadsPaused, artworkCacheError == nil else { return }
        artworkQueue.enqueue(sources, priority: priority)
        guard !artworkQueue.isEmpty, !isCachingArtwork else { return }
        isCachingArtwork = true
        let generation = artworkGeneration
        let namespace = artworkNamespace
        let force = artworkForceRefresh
        guard let client else { return }
        artworkWorkers = [Task { [weak self] in
            guard let self else { return }
            await withTaskGroup(of: Void.self) { group in
                for _ in 0..<3 {
                    group.addTask { @MainActor [weak self] in
                        guard let self else { return }
                        while generation == self.artworkGeneration, !Task.isCancelled,
                              !self.artworkQueue.isEmpty {
                            guard let source = self.artworkQueue.next() else { break }
                            do {
                                let url: URL
                                switch source {
                                case .song(let id): url = try await client.coverURL(for: id)
                                case .album(let name, let artist):
                                    url = try await client.albumCoverURL(for: name, artist: artist)
                                case .artist(let name): url = try await client.artistCoverURL(for: name)
                                }
                                let key = ArtworkCache.Key(namespace: namespace, source: source)
                                let hadLocalImage = await self.artworkCache.localURL(for: key) != nil
                                let changed = try await self.artworkCache.refresh(
                                    key: key, remoteURL: url, force: force)
                                guard generation == self.artworkGeneration, !Task.isCancelled else { return }
                                if changed {
                                    if !hadLocalImage { self.artworkCacheCompleted += 1 }
                                    self.coverVersions[source]?.value += 1
                                    if self.player.currentSong?.artworkSources.contains(source) == true {
                                        self.nowPlaying?.invalidateArtwork()
                                    }
                                }
                            } catch {
                                guard generation == self.artworkGeneration, !Task.isCancelled else { return }
                                self.artworkCacheFailures += 1
                                let nsError = error as NSError
                                if nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileWriteOutOfSpaceError {
                                    self.artworkCacheError = String(localized: "Storage space is low, so artwork downloads are paused; cached artwork is still available.")
                                    self.artworkQueue = ArtworkQueue()
                                } else if nsError.domain == NSURLErrorDomain,
                                          [NSURLErrorNotConnectedToInternet, NSURLErrorCannotConnectToHost,
                                           NSURLErrorCannotFindHost, NSURLErrorTimedOut,
                                           NSURLErrorNetworkConnectionLost].contains(nsError.code) {
                                    self.artworkCacheError = String(localized: "The NAS is temporarily unavailable; artwork download is paused and will resume at the next sync.")
                                    self.artworkQueue = ArtworkQueue()
                                }
                            }
                        }
                    }
                }
                await group.waitForAll()
            }
            guard generation == self.artworkGeneration else { return }
            self.isCachingArtwork = false
            if !self.artworkQueue.isEmpty {
                self.enqueueArtwork([], priority: .background)
            } else {
                await self.refreshArtworkCacheState()
            }
        }]
    }

    private func refreshArtworkCacheState() async {
        let namespace = artworkNamespace
        let generation = artworkGeneration
        let snapshot = await artworkCache.snapshot(namespace: namespace)
        guard namespace == artworkNamespace, generation == artworkGeneration else { return }
        artworkCacheUsedBytes = snapshot.byteCount
        artworkCacheCompleted = snapshot.entryCount
    }

    func clearArtworkCache() async {
        artworkDownloadsPaused = true
        stopArtworkWork()
        do {
            let generation = artworkGeneration
            try await artworkCache.clear(namespace: artworkNamespace)
            guard generation == artworkGeneration else { return }
            artworkImages.removeAllObjects()
            artworkRevision += 1
            nowPlaying?.invalidateArtwork()
            artworkCacheFailures = 0
            artworkCacheError = nil
            await refreshArtworkCacheState()
            showToast(String(localized: "Cleared local cover cache"), icon: "photo")
        } catch {
            artworkCacheError = String(localized: "Failed to clear artwork cache: \(error.localizedDescription)")
        }
    }

    private func startLyricsLoad(for song: Song) {
        lyricsTask?.cancel()
        currentLyrics = nil
        lyricsSource = nil
        lyricsLoading = true

        lyricsTask = Task { [weak self] in
            await self?.loadLyrics(for: song)
        }
    }

    private func loadLyrics(for song: Song) async {
        let service = await router.current()
        guard !Task.isCancelled, player.currentSong?.id == song.id else { return }

        let localLyrics = try? await service?.fetchLyrics(for: song)
        guard !Task.isCancelled, player.currentSong?.id == song.id else { return }

        if let localLyrics, !localLyrics.isEmpty {
            currentLyrics = localLyrics
            lyricsSource = .audioStation
            lyricsLoading = false
            return
        }

        if onlineLyricsEnabled, !connection.isDemo, service?.isDemo != true {
            do {
                if let online = try await onlineLyricsProvider.fetchLyrics(for: song) {
                    guard !Task.isCancelled, player.currentSong?.id == song.id else { return }
                    if onlineLyricsEnabled {
                        currentLyrics = online
                        lyricsSource = .lrclib
                    }
                }
            } catch {
                // Keep the normal no-lyrics state when the optional lookup fails.
            }
        }

        guard !Task.isCancelled, player.currentSong?.id == song.id else { return }
        lyricsLoading = false
    }

    func listeningProfile(_ period: ListeningPeriod) async throws -> ListeningProfile {
        let scope = activeScope
        if let event = player.currentPlayEvent { await recordPlayback(event, scope: scope) }
        guard scope == activeScope else { throw CancellationError() }
        return try await database.listeningProfile(scope: scope, period: period, songs: library.songs)
    }

    func listeningDay(_ date: Date) async throws -> [ListeningProfile.Play] {
        let scope = activeScope
        if let event = player.currentPlayEvent { await recordPlayback(event, scope: scope) }
        guard scope == activeScope else { throw CancellationError() }
        return try await database.listeningDay(scope: scope, date: date)
    }

    private func recordPlayback(_ event: PlayEvent, scope: LibraryScope) async {
        let generation = syncGeneration
        guard (try? await database.savePlay(event, scope: scope)) == true else { return }
        let recent = try? await database.recent(limit: 30, scope: scope)
        let listening = try? await database.homeListening(scope: scope)
        guard generation == syncGeneration, scope == activeScope else { return }
        if let recent { recentSongs = recent }
        if let listening { homeListening = listening }
        lastPlayedAt = event.startedAt
    }

    // MARK: - Search

    func searchResults(for query: String) async throws -> SearchResults {
        let index = try await currentSearchIndex()
        return try await runSearch(index: index, query: query)
    }

    func searchSongs(for query: String) async throws -> [Song] {
        let index = try await currentSearchIndex()
        let task = Task.detached(priority: .userInitiated) {
            try index.searchSongs(query)
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private struct SearchIndexKey: Equatable {
        let libraryRevision: Int
        let playlists: [Playlist]
        let favoriteCount: Int
    }

    private func currentSearchIndex() async throws -> MusicSearchIndex {
        let searchablePlaylists = [favoritesPlaylist] + playlists
        let key = SearchIndexKey(
            libraryRevision: libraryRevision,
            playlists: searchablePlaylists,
            favoriteCount: favorites.count
        )
        if searchIndexKey != key || searchIndex == nil {
            searchIndex?.cancel()
            let snapshot = library
            searchIndexKey = key
            searchIndex = Task.detached(priority: .userInitiated) {
                MusicSearchIndex(library: snapshot, playlists: searchablePlaylists)
            }
        }
        guard let searchIndex else { throw CancellationError() }
        let index = await searchIndex.value
        try Task.checkCancellation()
        guard key == searchIndexKey, key.libraryRevision == libraryRevision else { throw CancellationError() }
        return index
    }

    private func runSearch(index: MusicSearchIndex, query: String) async throws -> SearchResults {
        let task = Task.detached(priority: .userInitiated) {
            try index.search(query)
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    func addSearchTerm(_ term: String) {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        searchHistory.removeAll { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        searchHistory.insert(trimmed, at: 0)
        if searchHistory.count > 10 {
            searchHistory = Array(searchHistory.prefix(10))
        }
        preferences.searchHistory = searchHistory
        savePreferences()
    }

    func clearSearchHistory() {
        searchHistory = []
        preferences.searchHistory = []
        savePreferences()
    }

    // MARK: - Derived library data

    var songs: [Song] { library.songs }
    var localSongs: [Song] { cachedSongs }
    var albums: [Album] { summary.albums }
    var artists: [Artist] { summary.artists }
    var playlists: [Playlist] {
        localPlaylists + library.playlists.filter { !syncedPlaylistIDs.contains($0.id) }
    }

    /// 可以在 App 内编辑的歌单：本地歌单 + 普通 Audio Station 歌单。
    var editablePlaylists: [Playlist] {
        playlists.filter(\.isEditable)
    }

    var favoritesPlaylist: Playlist {
        Playlist(
            id: "local-favorites",
            name: String(localized: "My favorite music"),
            songCount: favorites.count,
            kind: .favorites,
            coverSongID: favorites.first?.id
        )
    }

    var homePlaylists: [Playlist] {
        [favoritesPlaylist] + playlists
    }

    var topPlaylists: [Playlist] {
        var cached = playlistSongsCache
        if connection.isDemo {
            for playlist in library.playlists {
                cached[playlist.id] = DemoContent.songs(in: playlist)
            }
        }
        return homeListening.rankedPlaylists(playlists, cached: cached)
    }

    var homeArtworkSongs: [Song] { summary.homeArtworkSongs }
    var popularArtists: [Artist] { summary.popularArtists }
    var recentlyAdded: [Song] { summary.recentlyAdded }

    var recentlyAddedForPlayback: [Song] {
        let dated = library.songs.filter { $0.addedAt != nil }
        return dated.isEmpty
            ? Array(library.songs.suffix(50).reversed())
            : Array(dated.sorted { ($0.addedAt ?? .distantPast) > ($1.addedAt ?? .distantPast) }.prefix(50))
    }

    /// How many newest songs the "Recently added" shortcut will play.
    var recentlyAddedCount: Int { recentlyAddedForPlayback.count }

    /// When the most recent song joined the library, when Audio Station (or
    /// the demo library) supplied an added date.
    var recentlyAddedUpdatedAt: Date? {
        recentlyAddedForPlayback.compactMap(\.addedAt).max()
    }

    var artistSections: [(key: String, artists: [Artist])] {
        let grouped = Dictionary(grouping: artists, by: \.sectionKey)
        let keys = grouped.keys.sorted { lhs, rhs in
            if lhs == "#" { return false }
            if rhs == "#" { return true }
            return lhs < rhs
        }
        return keys.map { ($0, (grouped[$0] ?? []).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) }
    }

    func song(id: String) -> Song? {
        summary.songsByID[id] ?? library.songs.first { $0.id == id }
    }

    func playlist(withID id: String) -> Playlist? {
        if id == favoritesPlaylist.id { return favoritesPlaylist }
        return playlists.first { $0.id == id }
    }

    var hasLibrary: Bool { !library.songs.isEmpty }

    var connectionBadge: String {
        switch connection {
        case .demo: return String(localized: "Demo")
        case .connected: return String(localized: "Online")
        case .connecting: return String(localized: "Connecting")
        case .failed: return String(localized: "Offline")
        case .unconfigured: return String(localized: "Not Connected")
        }
    }

    // MARK: - Preferences

    func setAppearance(_ appearance: Appearance) {
        self.appearance = appearance
        preferences.appearance = appearance
        savePreferences()
    }

    func setArtistLayout(_ layout: ArtistLayout) {
        artistLayout = layout
        preferences.artistLayout = layout
        savePreferences()
    }

    func setOnlineLyricsEnabled(_ enabled: Bool) {
        onlineLyricsEnabled = enabled
        preferences.onlineLyricsEnabled = enabled
        savePreferences()

        if enabled, currentLyrics == nil, let song = player.currentSong {
            startLyricsLoad(for: song)
        }
    }

    func setAudioCacheLimit(_ bytes: Int64) {
        let limit = max(0, bytes)
        audioCacheLimitBytes = limit
        preferences.audioCacheLimitBytes = limit
        savePreferences()

        if limit == 0 { stopFavoriteAudioCaching() }
        let cacheEpoch = favoriteAudioCacheEpoch
        Task {
            try? await audioCache.setLimit(limit)
            await refreshAudioCacheState()
            if limit > 0, cacheEpoch == favoriteAudioCacheEpoch {
                scheduleFavoriteAudioCaching(
                    favorites,
                    generation: syncGeneration,
                    namespace: artworkNamespace
                )
            }
        }
    }

    func clearAudioCache() {
        stopFavoriteAudioCaching()
        Task {
            try? await audioCache.clear()
            await refreshAudioCacheState()
            showToast(String(localized: "Cleared local song cache"), icon: "internaldrive")
        }
    }

    private func refreshAudioCacheState() async {
        guard let snapshot = try? await audioCache.snapshot() else { return }
        cachedSongs = snapshot.entries.map(\.song)
        audioCacheUsedBytes = snapshot.usedBytes
        audioCacheLimitBytes = snapshot.limitBytes
    }

    func setRememberPassword(_ remember: Bool) {
        preferences.rememberPassword = remember
        savePreferences()
        if let config = preferences.config {
            if remember {
                // The password is saved on the next successful connect.
            } else {
                credentials.deletePassword(account: config.account, host: config.host)
            }
        }
    }

    var savedConfiguration: ServerConfiguration? { preferences.config }

    func storedPassword() -> String? {
        guard let config = preferences.config else { return nil }
        return (try? credentials.loadPassword(account: config.account, host: config.host)) ?? nil
    }

    private func savePreferences() {
        preferences.appearance = appearance
        preferences.searchHistory = searchHistory
        preferencesStore.save(preferences)
    }

    // MARK: - Sleep timer

    func startSleepTimer(minutes: Int) {
        cancelSleepTimer()
        let end = Date().addingTimeInterval(TimeInterval(minutes * 60))
        sleepTimerEnd = end
        showToast(String(localized: "Playback will stop in \(minutes) minutes"), icon: "moon.zzz.fill")
        sleepTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(minutes) * 60 * 1_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.player.pause()
            self.sleepTimerEnd = nil
            self.showToast(String(localized: "Sleep Timer: Playback Paused"), icon: "moon.zzz.fill")
        }
    }

    func cancelSleepTimer() {
        sleepTask?.cancel()
        sleepTask = nil
        sleepTimerEnd = nil
    }

    // MARK: - Toast

    func showToast(_ text: String, icon: String = "checkmark.circle.fill") {
        toastTask?.cancel()
        let message = ToastMessage(text: text, icon: icon)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            toast = message
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled, let self else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                if self.toast == message {
                    self.toast = nil
                }
            }
        }
    }
}
