import SwiftUI
import SynoMusicCore
import Observation
import UIKit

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
            case .home: return "推荐"
            case .playlists: return "歌单"
            case .favorites: return "喜欢"
            case .artists: return "歌手"
            case .profile: return "我的"
            }
        }

        var icon: String {
            switch self {
            case .home: return "sparkles"
            case .playlists: return "music.note.list"
            case .favorites: return "heart"
            case .artists: return "person.wave.2"
            case .profile: return "person.crop.circle"
            }
        }

        var selectedIcon: String {
            switch self {
            case .home: return "sparkles"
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
    var onlineLyricsEnabled = true
    var audioCacheLimitBytes: Int64 = AudioCache.defaultLimitBytes
    var audioCacheUsedBytes: Int64 = 0
    var connection: ConnectionState = .unconfigured
    var isSyncing = false
    var syncProgress = ""
    var syncError: String?
    var toast: ToastMessage?
    var searchHistory: [String] = []
    var sleepTimerEnd: Date?

    // MARK: - Library state

    var library: MusicLibrary = .empty
    var favorites: [Song] = []
    var favoriteIDs: Set<String> = []
    var recentSongs: [Song] = []
    var cachedSongs: [Song] = []
    var localPlaylists: [Playlist] = []
    var dailySongs: [Song] = []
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
    @ObservationIgnored private let credentials = KeychainCredentialStore()
    @ObservationIgnored private let preferencesStore = PreferencesStore()
    @ObservationIgnored private let onlineLyricsProvider = LRCLIBLyricsProvider()

    @ObservationIgnored private var preferences = AppPreferences()
    @ObservationIgnored private var client: SynologyClient?
    @ObservationIgnored private var nowPlaying: NowPlayingController?
    @ObservationIgnored private var didBootstrap = false
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var sleepTask: Task<Void, Never>?
    @ObservationIgnored private var lyricsTask: Task<Void, Never>?
    @ObservationIgnored private var coverURLCache: [String: URL] = [:]
    @ObservationIgnored private var artistArtworkURLCache: [String: [URL]] = [:]
    @ObservationIgnored private var artistPhotoURLCache: [String: URL] = [:]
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

        let router = ServiceRouter()
        let audioCache = AudioCache()
        self.router = router
        self.audioCache = audioCache
        self.player = PlayerEngine(resolveSource: { song in
            if let cached = await audioCache.cachedSource(for: song) {
                return cached
            }
            guard let service = await router.current() else {
                throw SynologyError.invalidConfiguration("还没有连接音乐库")
            }
            return try await service.streamSource(for: song)
        })
    }

    // MARK: - Lifecycle

    func bootstrap() async {
        guard !didBootstrap else { return }
        didBootstrap = true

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
        appearance = preferences.appearance
        onlineLyricsEnabled = preferences.onlineLyricsEnabled
        searchHistory = preferences.searchHistory
        audioCacheLimitBytes = preferences.audioCacheLimitBytes
        try? await audioCache.setLimit(preferences.audioCacheLimitBytes)
        await refreshAudioCacheState()

        player.onTrackChanged = { [weak self] song in
            Task { @MainActor [weak self] in
                await self?.handleTrackChanged(song)
            }
        }
        player.onPlaybackRecorded = { [weak self] song in
            Task { @MainActor [weak self] in
                await self?.recordPlayback(song)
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

        let controller = NowPlayingController(player: player) { [weak self] song in
            await self?.lockScreenArtwork(for: song)
        }
        nowPlaying = controller
        controller.activate()

        await loadLocalState()
        if preferences.config != nil,
           let cached = (try? await database.loadLibrary()) ?? nil {
            library = cached
            dailySongs = DailyMix.songs(from: cached.songs, limit: 30)
        }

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
            if let password = stored {
                do {
                    try await connect(
                        config: config,
                        password: password,
                        otpCode: nil,
                        rememberPassword: true
                    )
                    return
                } catch {
                    connection = .failed(message: error.localizedDescription)
                    syncError = error.localizedDescription
                }
            }
        }

        connection = .unconfigured
        if !preferences.hasCompletedOnboarding {
            showOnboarding = true
        } else if preferences.config != nil {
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
        if connection.isDemo {
            await loadLocalState()
            return
        }
        await syncLibrary()
    }

    // MARK: - Connection

    func connect(
        config: ServerConfiguration,
        password: String,
        otpCode: String?,
        rememberPassword: Bool
    ) async throws {
        let wasDemo = connection.isDemo
        syncGeneration += 1
        connection = .connecting
        syncError = nil
        syncProgress = "正在登录…"

        let client = SynologyClient()
        do {
            _ = try await client.connect(
                configuration: config,
                password: password,
                otpCode: otpCode
            )

            self.client = client
            let service = LiveMusicService(client: client)
            await router.set(service)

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
            coverURLCache = [:]
            artistArtworkURLCache = [:]
            artistPhotoURLCache = [:]
            player.stopAndClear()
            nowPlaying?.clear()
            showOnboarding = false
            showLogin = false
            showToast("已连接到 \(config.host)", icon: "wifi")
            await syncLibrary()
        } catch {
            await router.set(wasDemo ? DemoMusicService() : nil)
            Task { await client.disconnect() }
            self.client = nil
            isSyncing = false
            syncProgress = ""
            connection = wasDemo ? .demo : .failed(message: error.localizedDescription)
            throw error
        }
    }

    func signOut() async {
        syncGeneration += 1
        isSyncing = false
        syncProgress = ""
        player.stopAndClear()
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
        localPlaylists = []
        dailySongs = []
        currentLyrics = nil
        lyricsSource = nil
        playlistSongsCache = [:]
        coverURLCache = [:]
        artistArtworkURLCache = [:]
        artistPhotoURLCache = [:]
        serverDescription = nil
        connection = .unconfigured
        showLogin = true
    }

    func startDemo() async {
        syncGeneration += 1
        isSyncing = false
        syncProgress = ""
        player.stopAndClear()
        nowPlaying?.clear()
        if let client {
            Task { await client.disconnect() }
        }
        client = nil
        await router.set(DemoMusicService())

        preferences.demoEnabled = true
        preferences.hasCompletedOnboarding = true
        savePreferences()

        connection = .demo
        activeScope = .demo
        library = DemoContent.library
        localPlaylists = []
        playlistSongsCache = [:]
        playlistLoadingIDs = []
        coverURLCache = [:]
        artistArtworkURLCache = [:]
        artistPhotoURLCache = [:]
        dailySongs = DailyMix.songs(from: DemoContent.songs, limit: 30)
        serverDescription = "本地演示 · 原创合成音频"
        isSyncing = false
        syncProgress = ""
        syncError = nil
        showOnboarding = false
        showLogin = false
        showPlayer = false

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

    func syncLibrary() async {
        guard !isSyncing else { return }
        guard let service = await router.current() else { return }
        let generation = syncGeneration
        if service.isDemo {
            library = DemoContent.library
            dailySongs = DailyMix.songs(from: DemoContent.songs, limit: 30)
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

            for _ in 0..<200 {
                let page = try await service.fetchSongsPage(offset: offset, limit: 500)
                guard generation == syncGeneration else { return }
                total = page.total
                let countBefore = songs.count
                for song in page.songs where seen.insert(song.id).inserted {
                    songs.append(song)
                }
                if total > 0 {
                    syncProgress = "正在同步歌曲 \(min(songs.count, total))/\(total)"
                } else {
                    syncProgress = "已同步 \(songs.count) 首歌曲"
                }
                if page.songs.isEmpty { break }
                if total > 0 && songs.count >= total { break }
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
                syncError = "歌曲已同步，但歌单加载失败：\(error.localizedDescription)"
            }
            if !playlistsLoaded,
               let cached = (try? await database.loadLibrary()) ?? nil {
                // Do not wipe a usable playlist cache just because this one
                // request failed.
                playlists = cached.playlists
            }

            guard generation == syncGeneration else { return }
            library = MusicLibrary(songs: songs, playlists: playlists, syncedAt: Date())
            playlistSongsCache = [:]
            dailySongs = DailyMix.songs(from: songs, limit: 30)
            serverDescription = await service.serverDescription()
            do {
                try await database.saveLibrary(library)
            } catch {
                syncError = "本地数据库写入失败：\(error.localizedDescription)"
            }
            await loadLocalState()
        } catch {
            guard generation == syncGeneration else { return }
            syncError = error.localizedDescription
            if let synologyError = error as? SynologyError,
               case .sessionExpired = synologyError {
                connection = .failed(message: error.localizedDescription)
                showToast("登录已过期，请重新连接 NAS", icon: "exclamationmark.triangle.fill")
            }
        }
    }

    private func loadLocalState() async {
        do {
            favorites = try await database.favorites(scope: activeScope)
            favoriteIDs = Set(favorites.map(\.id))
            recentSongs = try await database.recent(limit: 30, scope: activeScope)
            localPlaylists = try await database.localPlaylists(scope: activeScope)
        } catch {
            favorites = []
            favoriteIDs = []
            recentSongs = []
            localPlaylists = []
        }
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

    func play(_ song: Song, context: [Song]? = nil) {
        if let context, !context.isEmpty,
           let index = context.firstIndex(where: { $0.id == song.id }) {
            player.play(songs: context, startingAt: index)
        } else if let index = library.songs.firstIndex(where: { $0.id == song.id }), (context?.isEmpty ?? true) {
            player.play(songs: library.songs, startingAt: index)
        } else {
            player.play(song: song)
        }
    }

    func playAll(_ songs: [Song], shuffled: Bool = false) {
        guard !songs.isEmpty else {
            showToast("这里还没有歌曲", icon: "music.note")
            return
        }
        player.play(songs: songs, startingAt: 0, shuffle: shuffled)
    }

    func shuffleAll() {
        playAll(library.songs, shuffled: true)
    }

    func playPlaylist(_ playlist: Playlist, shuffled: Bool = false) {
        Task {
            let songs = await playlistSongs(for: playlist)
            guard !songs.isEmpty else {
                showToast("歌单里还没有歌曲", icon: "music.note")
                return
            }
            player.play(songs: songs, startingAt: 0, shuffle: shuffled)
        }
    }

    func playAlbum(_ album: Album, shuffled: Bool = false) {
        let songs = library.songs(inAlbum: album)
        playAll(songs, shuffled: shuffled)
    }

    func playArtist(_ artist: Artist, shuffled: Bool = false) {
        let songs = library.songs(byArtist: artist)
        playAll(songs, shuffled: shuffled)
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
                showToast("歌单加载失败：\(error.localizedDescription)", icon: "exclamationmark.triangle.fill")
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
                showToast("网络不可用，已加载本地缓存的歌单", icon: "wifi.slash")
                return cached
            }
            showToast("歌单加载失败：\(error.localizedDescription)", icon: "exclamationmark.triangle.fill")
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
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        return library.albums.filter { album in
            let albumMatches = album.artist.compare(artist.name, options: options) == .orderedSame
            return albumMatches || library.songs(inAlbum: album).contains {
                $0.matchesArtist(named: artist.name)
            }
        }
    }

    func toggleFavorite(_ song: Song) async {
        let liked: Bool
        do {
            liked = try await database.toggleFavorite(song, scope: activeScope)
        } catch {
            showToast("收藏失败：\(error.localizedDescription)", icon: "exclamationmark.triangle.fill")
            return
        }
        await loadLocalState()
        Haptics.success()
        showToast(
            liked ? "已添加到「我喜欢」" : "已取消喜欢",
            icon: liked ? "heart.fill" : "heart.slash"
        )
    }

    @discardableResult
    func createPlaylist(named rawName: String) async -> Playlist? {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            showToast("请输入歌单名称", icon: "music.note.list")
            return nil
        }
        guard !localPlaylists.contains(where: {
            $0.displayName.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
        }) else {
            showToast("已经有同名歌单了", icon: "exclamationmark.circle")
            return nil
        }

        do {
            let playlist = try await database.createLocalPlaylist(named: name, scope: activeScope)
            localPlaylists.insert(playlist, at: 0)
            Haptics.success()
            showToast("已创建歌单「\(playlist.displayName)」", icon: "music.note.list")
            return playlist
        } catch {
            showToast("创建歌单失败：\(error.localizedDescription)", icon: "exclamationmark.triangle.fill")
            return nil
        }
    }

    func renamePlaylist(_ playlist: Playlist, to rawName: String) async {
        guard playlist.isLocal else {
            showToast("Audio Station 歌单请在群晖中修改", icon: "lock.fill")
            return
        }
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            showToast("歌单名称不能为空", icon: "music.note.list")
            return
        }

        do {
            try await database.renameLocalPlaylist(id: playlist.id, name: name, scope: activeScope)
            if let index = localPlaylists.firstIndex(where: { $0.id == playlist.id }) {
                localPlaylists[index].name = name
                localPlaylists[index].updatedAt = Date()
            }
            showToast("歌单已重命名", icon: "pencil")
        } catch {
            showToast("重命名失败：\(error.localizedDescription)", icon: "exclamationmark.triangle.fill")
        }
    }

    @discardableResult
    func deletePlaylist(_ playlist: Playlist) async -> Bool {
        guard playlist.isLocal else {
            showToast("Audio Station 歌单请在群晖中删除", icon: "lock.fill")
            return false
        }

        do {
            try await database.deleteLocalPlaylist(id: playlist.id, scope: activeScope)
            localPlaylists.removeAll { $0.id == playlist.id }
            playlistSongsCache.removeValue(forKey: playlist.id)
            showToast("已删除「\(playlist.displayName)」", icon: "trash")
            return true
        } catch {
            showToast("删除歌单失败：\(error.localizedDescription)", icon: "exclamationmark.triangle.fill")
            return false
        }
    }

    @discardableResult
    func add(_ song: Song, to playlist: Playlist) async -> Bool {
        guard playlist.isLocal else {
            showToast("Audio Station 歌单是只读的，可在群晖中添加歌曲", icon: "lock.fill")
            return false
        }
        if playlistSongsCache[playlist.id]?.contains(where: { $0.id == song.id }) == true {
            showToast("这首歌曲已经在歌单里了", icon: "checkmark.circle")
            return false
        }

        do {
            let inserted = try await database.addSong(
                song,
                toLocalPlaylist: playlist.id,
                scope: activeScope
            )
            guard inserted else {
                showToast("这首歌曲已经在歌单里了", icon: "checkmark.circle")
                return false
            }
            if var cached = playlistSongsCache[playlist.id] {
                cached.append(song)
                playlistSongsCache[playlist.id] = cached
            } else {
                playlistSongsCache[playlist.id] = try await database.localPlaylistSongs(
                    playlistID: playlist.id,
                    scope: activeScope
                )
            }
            await refreshLocalPlaylistMetadata()
            showToast("已添加到「\(playlist.displayName)」", icon: "text.badge.plus")
            return true
        } catch {
            showToast("添加歌曲失败：\(error.localizedDescription)", icon: "exclamationmark.triangle.fill")
            return false
        }
    }

    @discardableResult
    func remove(_ song: Song, from playlist: Playlist) async -> Bool {
        guard playlist.isLocal else {
            showToast("Audio Station 歌单是只读的", icon: "lock.fill")
            return false
        }

        do {
            let removed = try await database.removeSong(
                song,
                fromLocalPlaylist: playlist.id,
                scope: activeScope
            )
            guard removed else { return false }
            if let cached = playlistSongsCache[playlist.id] {
                playlistSongsCache[playlist.id] = cached.filter { $0.id != song.id }
            }
            await refreshLocalPlaylistMetadata()
            showToast("已从歌单移除", icon: "minus.circle")
            return true
        } catch {
            showToast("移除歌曲失败：\(error.localizedDescription)", icon: "exclamationmark.triangle.fill")
            return false
        }
    }

    private func refreshLocalPlaylistMetadata() async {
        if let refreshed = try? await database.localPlaylists(scope: activeScope) {
            localPlaylists = refreshed
        }
    }

    func isFavorite(_ song: Song) -> Bool {
        favoriteIDs.contains(song.id)
    }

    func toggleFavoriteForCurrent() async {
        guard let song = player.currentSong else { return }
        await toggleFavorite(song)
    }

    func addToQueue(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        player.addToQueue(songs)
        showToast("已加入播放队列（\(songs.count) 首）", icon: "text.badge.plus")
    }

    func playNext(_ song: Song) {
        if player.currentSong == nil {
            play(song)
            return
        }
        player.addToQueue([song], playNext: true)
        showToast("已设为下一首播放", icon: "text.line.first.and.arrowtriangle.forward")
    }

    func removeFromQueue(_ song: Song) {
        player.removeFromQueue(songID: song.id)
    }

    func playerDidChange() {
        nowPlaying?.refresh()
    }

    func coverURL(for song: Song) async -> URL? {
        guard !connection.isDemo else { return nil }
        if let cached = coverURLCache[song.id] {
            return cached
        }
        guard let service = await router.current(),
              let url = await service.coverURL(for: song) else { return nil }
        coverURLCache[song.id] = url
        return url
    }

    func artistArtworkURLs(for song: Song) async -> [URL] {
        guard !connection.isDemo else { return [] }
        if let cached = artistArtworkURLCache[song.id] {
            return cached
        }
        guard let service = await router.current() else { return [] }
        let urls = await service.artworkURLs(for: song)
        artistArtworkURLCache[song.id] = urls
        return urls
    }

    func artistPhotoURL(for artist: Artist) async -> URL? {
        guard !connection.isDemo else { return nil }
        if let cached = artistPhotoURLCache[artist.id] {
            return cached
        }
        guard let service = await router.current(),
              let url = await service.artistCoverURL(for: artist) else { return nil }
        artistPhotoURLCache[artist.id] = url
        return url
    }

    func lockScreenArtwork(for song: Song) async -> UIImage? {
        if let url = await coverURL(for: song),
           let image = await CoverImageCache.shared.image(for: url) {
            return image
        }
        return ArtworkRenderer.placeholder(seed: song.visualSeed, title: song.unknownSafeTitle)
    }

    private func handleTrackChanged(_ song: Song) async {
        lyricsTask?.cancel()
        currentLyrics = nil
        lyricsSource = nil
        lyricsLoading = true

        guard let service = await router.current() else {
            lyricsLoading = false
            return
        }

        let localLyrics: Lyrics?
        do {
            localLyrics = try await service.fetchLyrics(for: song)
        } catch {
            guard !Task.isCancelled, player.currentSong?.id == song.id else { return }
            lyricsLoading = false
            return
        }
        guard !Task.isCancelled else { return }
        guard player.currentSong?.id == song.id else { return }

        if let localLyrics, !localLyrics.isEmpty {
            currentLyrics = localLyrics
            lyricsSource = .audioStation
            lyricsLoading = false
            return
        }

        if onlineLyricsEnabled, !service.isDemo {
            do {
                if let online = try await onlineLyricsProvider.fetchLyrics(for: song) {
                    guard !Task.isCancelled,
                          onlineLyricsEnabled,
                          player.currentSong?.id == song.id else { return }
                    currentLyrics = online
                    lyricsSource = .lrclib
                }
            } catch {
                // Keep the normal no-lyrics state when the optional lookup fails.
            }
        }

        guard !Task.isCancelled, player.currentSong?.id == song.id else { return }
        lyricsLoading = false
    }

    private func recordPlayback(_ song: Song) async {
        try? await database.recordPlay(song, scope: activeScope)
        if let recent = try? await database.recent(limit: 30, scope: activeScope) {
            recentSongs = recent
        }
    }

    // MARK: - Search

    func searchResults(for query: String) -> SearchResults {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return SearchResults() }

        let songs = library.songs.filter { $0.matches(needle) }
        let artists = library.artists.filter { $0.displayName.lowercased().contains(needle) }
        let albums = library.albums.filter {
            $0.displayName.lowercased().contains(needle) || $0.displayArtist.lowercased().contains(needle)
        }
        var playlists = self.playlists.filter { $0.displayName.lowercased().contains(needle) }
        if favoritesPlaylist.displayName.lowercased().contains(needle) {
            playlists.insert(favoritesPlaylist, at: 0)
        }
        return SearchResults(songs: songs, artists: artists, albums: albums, playlists: playlists)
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
    var albums: [Album] { library.albums }
    var artists: [Artist] { library.artists }
    var playlists: [Playlist] { localPlaylists + library.playlists }

    var favoritesPlaylist: Playlist {
        Playlist(
            id: "local-favorites",
            name: "我喜欢的音乐",
            songCount: favorites.count,
            kind: .favorites,
            coverSongID: favorites.first?.id
        )
    }

    var homePlaylists: [Playlist] {
        [favoritesPlaylist] + playlists
    }

    var popularArtists: [Artist] {
        library.artists.sorted {
            if $0.songCount == $1.songCount {
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            return $0.songCount > $1.songCount
        }
    }

    var recentlyAdded: [Song] {
        let withDates = library.songs.filter { $0.addedAt != nil }
        if !withDates.isEmpty {
            return Array(withDates.sorted { ($0.addedAt ?? .distantPast) > ($1.addedAt ?? .distantPast) }.prefix(6))
        }
        return Array(library.songs.suffix(6).reversed())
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
        library.songs.first { $0.id == id }
    }

    func playlist(withID id: String) -> Playlist? {
        if id == favoritesPlaylist.id { return favoritesPlaylist }
        return playlists.first { $0.id == id }
    }

    var hasLibrary: Bool { !library.songs.isEmpty }

    var connectionBadge: String {
        switch connection {
        case .demo: return "演示"
        case .connected: return "在线"
        case .connecting: return "连接中"
        case .failed: return "离线"
        case .unconfigured: return "未连接"
        }
    }

    // MARK: - Preferences

    func setAppearance(_ appearance: Appearance) {
        self.appearance = appearance
        preferences.appearance = appearance
        savePreferences()
    }

    func setOnlineLyricsEnabled(_ enabled: Bool) {
        onlineLyricsEnabled = enabled
        preferences.onlineLyricsEnabled = enabled
        savePreferences()

        if enabled, currentLyrics == nil, let song = player.currentSong {
            Task { await handleTrackChanged(song) }
        }
    }

    func setAudioCacheLimit(_ bytes: Int64) {
        let limit = max(0, bytes)
        audioCacheLimitBytes = limit
        preferences.audioCacheLimitBytes = limit
        savePreferences()

        Task {
            try? await audioCache.setLimit(limit)
            await refreshAudioCacheState()
        }
    }

    func clearAudioCache() {
        Task {
            try? await audioCache.clear()
            await refreshAudioCacheState()
            showToast("已清除本地歌曲缓存", icon: "internaldrive")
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
        showToast("将在 \(minutes) 分钟后停止播放", icon: "moon.zzz.fill")
        sleepTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(minutes) * 60 * 1_000_000_000)
            guard !Task.isCancelled, let self else { return }
            self.player.pause()
            self.sleepTimerEnd = nil
            self.showToast("定时关闭：已暂停播放", icon: "moon.zzz.fill")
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
