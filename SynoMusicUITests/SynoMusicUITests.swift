import XCTest

final class SynoMusicUITests: XCTestCase {
    private var app: XCUIApplication!
    private let englishLaunchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demo"] + englishLaunchArguments
        app.launch()
    }

    override func tearDownWithError() throws {
        app = nil
    }

    func testDemoBrowsePlayAndManage() throws {
        XCTAssertTrue(app.buttons["homeQuickResume"].waitForExistence(timeout: 20), "Home screen should load in demo mode")
        snap("01-home")

        // 搜索
        app.buttons["homeSearch"].tap()
        let searchField = app.textFields["searchField"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 10))
        searchField.tap()
        searchField.typeText("Midnight\n")
        XCTAssertTrue(app.descendants(matching: .any)["songRow-demo-7"].waitForExistence(timeout: 10))
        sleep(1)
        snap("08-search")
        app.buttons["Cancel"].tap()

        // 歌单标签页
        app.buttons["tab-playlists"].tap()
        XCTAssertTrue(app.staticTexts["My Playlists"].waitForExistence(timeout: 10))
        snap("02-playlists")

        let allAlbums = app.descendants(matching: .any)["allAlbumsShortcut"]
        XCTAssertTrue(allAlbums.waitForExistence(timeout: 5))
        allAlbums.tap()
        XCTAssertTrue(app.staticTexts["All music organized by album"].waitForExistence(timeout: 10))
        let nightAlbum = app.buttons["allAlbum-夜航"]
        XCTAssertTrue(nightAlbum.waitForExistence(timeout: 10))
        nightAlbum.tap()
        XCTAssertTrue(app.staticTexts["Play all"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["songRow-demo-1"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Play all"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()

        let playlist = app.descendants(matching: .any)["gridPlaylist-demo-playlist-1"]
        XCTAssertTrue(playlist.waitForExistence(timeout: 10))
        playlist.tap()
        XCTAssertTrue(app.staticTexts["深夜驾驶"].waitForExistence(timeout: 10))
        snap("03-playlist-detail")

        let songRow = app.descendants(matching: .any)["songRow-demo-7"]
        XCTAssertTrue(songRow.waitForExistence(timeout: 10))
        songRow.tap()

        let openPlayer = app.descendants(matching: .any)["openPlayerButton"].firstMatch
        XCTAssertTrue(openPlayer.waitForExistence(timeout: 15), "Mini player should appear after playing a song")
        snap("04-mini-player")
        openPlayer.tap()

        XCTAssertTrue(app.descendants(matching: .any)["playPauseButton"].waitForExistence(timeout: 15), "Full player should open")
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 25), "Demo audio should start playing")
        snap("05-player")

        app.descendants(matching: .any)["vinylLyricsToggle"].firstMatch.tap()
        sleep(1)
        XCTAssertTrue(app.staticTexts["Headlights carve the empty road"].waitForExistence(timeout: 8), "Lyrics should load from the service")
        snap("06-lyrics")

        app.descendants(matching: .any)["queueButton"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Now Playing"].waitForExistence(timeout: 10))
        snap("07-queue")
        let queueHeader = app.staticTexts["Now Playing"]
        queueHeader.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))

        app.descendants(matching: .any)["playerClose"].firstMatch.tap()
        XCTAssertTrue(app.buttons["tab-favorites"].waitForExistence(timeout: 10))

        // 我喜欢
        app.buttons["tab-favorites"].tap()
        XCTAssertTrue(app.staticTexts["My favorite music"].waitForExistence(timeout: 10))
        snap("09-favorites")

        // 歌手
        app.buttons["tab-artists"].tap()
        XCTAssertTrue(app.staticTexts["Artists"].waitForExistence(timeout: 10))
        snap("10-artists")
        app.swipeUp()
        let artistRow = app.descendants(matching: .any)["artistRow-晚风电台"]
        if artistRow.waitForExistence(timeout: 5) {
            artistRow.tap()
            XCTAssertTrue(app.staticTexts["Popular Songs"].waitForExistence(timeout: 10))
            snap("11-artist-detail")
            app.navigationBars.buttons.firstMatch.tap()
        }

        // 我的 + 登录
        app.buttons["tab-profile"].tap()
        XCTAssertTrue(app.staticTexts["My"].waitForExistence(timeout: 10))
        snap("12-profile")
        app.swipeUp()
        app.buttons["serverRow"].tap()
        XCTAssertTrue(app.staticTexts["Connect your music library"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.textFields["quickConnectID"].waitForExistence(timeout: 10))
        snap("13-login")
        app.buttons["Cancel"].tap()
    }

    func testOnboardingFlow() throws {
        app.terminate()
        app.launchArguments = ["-reset"] + englishLaunchArguments
        app.launch()
        XCTAssertTrue(app.buttons["Connect to my Synology"].waitForExistence(timeout: 15), "Welcome screen should appear")
        snap("14-welcome")
        app.buttons["Connect to my Synology"].tap()
        XCTAssertTrue(app.staticTexts["Connect your music library"].waitForExistence(timeout: 10), "Login sheet should appear")
        XCTAssertTrue(app.textFields["quickConnectID"].waitForExistence(timeout: 10), "QuickConnect ID should be the default connection method")
        snap("15-login")
        app.buttons["Cancel"].tap()
    }

    func testHomeQuickPlayCardsStartPlayback() throws {
        XCTAssertTrue(app.buttons["homeQuickResume"].waitForExistence(timeout: 20))
        for identifier in ["homeQuickResume", "homeQuickFavorites", "homeQuickRoam", "homeQuickRecent"] {
            XCTAssertTrue(app.buttons[identifier].exists, "Missing quick-play button \(identifier)")
        }
        XCTAssertFalse(app.buttons["homeAllSongs"].exists, "Quick play should no longer show a More entry")
        XCTAssertTrue(
            app.staticTexts["Recently added"].exists,
            "The recently added card title should not include the song count"
        )

        app.buttons["homeQuickFavorites"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["openPlayerButton"].waitForExistence(timeout: 15),
            "Tapping a quick-play card should start playback"
        )
    }

    func testFavoritesFirstScreen() throws {
        XCTAssertTrue(app.buttons["homeQuickResume"].waitForExistence(timeout: 20))
        app.buttons["tab-favorites"].tap()
        XCTAssertTrue(app.staticTexts["My favorite music"].waitForExistence(timeout: 10))
        snap("01-favorites")
    }

    func testAllSongsShowsArtistArtworkFallback() throws {
        XCTAssertTrue(app.buttons["homeQuickResume"].waitForExistence(timeout: 20))
        openAllSongs()
        XCTAssertTrue(app.navigationBars["All songs"].waitForExistence(timeout: 10))
        XCTAssertTrue(
            app.descendants(matching: .any)["songRow-demo-1"].waitForExistence(timeout: 10)
        )
        snap("16-all-songs-artist-artwork")
    }

    func testMiniPlayerUsesSharedSongArtwork() throws {
        app.terminate()
        app.launchArguments = ["-demo", "-autoplay"] + englishLaunchArguments
        app.launch()

        XCTAssertTrue(
            app.descendants(matching: .any)["openPlayerButton"].waitForExistence(timeout: 20)
        )
        snap("17-mini-player-shared-artwork")
    }

    func testArtistListUsesSharedAvatarFallback() throws {
        XCTAssertTrue(app.buttons["homeQuickResume"].waitForExistence(timeout: 20))
        app.buttons["tab-artists"].tap()
        XCTAssertTrue(app.staticTexts["Artists"].waitForExistence(timeout: 10))

        let artistRow = app.descendants(matching: .any)["artistRow-晚风电台"]
        if !artistRow.waitForExistence(timeout: 3) {
            app.swipeUp()
        }
        XCTAssertTrue(artistRow.waitForExistence(timeout: 10))
        snap("18-artist-list-shared-avatars")
    }

    func testPlayerSwipesBetweenTracks() throws {
        app.terminate()
        app.launchArguments = ["-demo", "-autoplay", "-openPlayer"] + englishLaunchArguments
        app.launch()

        XCTAssertTrue(app.descendants(matching: .any)["playPauseButton"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Midnight Drive"].waitForExistence(timeout: 10))

        app.swipeLeft()
        XCTAssertTrue(app.staticTexts["Chrome Hearts"].waitForExistence(timeout: 10))

        app.swipeRight()
        XCTAssertTrue(app.staticTexts["Midnight Drive"].waitForExistence(timeout: 10))
    }

    private func openHomeAlbums() {
        XCTAssertTrue(app.buttons["homeQuickResume"].waitForExistence(timeout: 20))
        let button = app.buttons["homeAllAlbums"]
        for _ in 0..<4 {
            if button.exists && button.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        XCTAssertTrue(button.isHittable)
        button.tap()
    }

    func testHomeAlbumRecommendationOpensAllAlbums() throws {
        openHomeAlbums()
        XCTAssertTrue(app.navigationBars["All Albums"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["All music organized by album"].waitForExistence(timeout: 10))
    }

    func testHomeAllSongsOpensSongList() throws {
        XCTAssertTrue(app.buttons["homeQuickResume"].waitForExistence(timeout: 20))
        openAllSongs()
        XCTAssertTrue(app.navigationBars["All songs"].waitForExistence(timeout: 10))

        let recentSong = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "songRow-"))
            .firstMatch
        XCTAssertTrue(recentSong.waitForExistence(timeout: 10))
    }

    func testCreatePlaylistFromAlbum() throws {
        app.terminate()
        app.launchArguments = ["-reset", "-demo"] + englishLaunchArguments
        app.launch()
        openHomeAlbums()
        let album = app.buttons["allAlbum-夜航"]
        XCTAssertTrue(album.waitForExistence(timeout: 10))
        album.tap()
        app.buttons["createPlaylistFromAlbum"].tap()
        let name = app.textFields["Playlist Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "夜航")
        app.alerts.buttons["Create"].tap()
        app.buttons["tab-playlists"].tap()
        let playlist = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "gridPlaylist-local-"))
            .firstMatch
        XCTAssertTrue(playlist.waitForExistence(timeout: 10))
        playlist.tap()
        XCTAssertTrue(app.descendants(matching: .any)["songRow-demo-1"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["songRow-demo-2"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["songRow-demo-3"].exists)
    }

    func testCreateLocalPlaylistAndAddSong() throws {
        app.terminate()
        app.launchArguments = ["-reset", "-demo"] + englishLaunchArguments
        app.launch()

        XCTAssertTrue(app.buttons["homeQuickResume"].waitForExistence(timeout: 20))
        app.buttons["tab-playlists"].tap()
        XCTAssertTrue(app.staticTexts["My Playlists"].waitForExistence(timeout: 10))

        app.buttons["createPlaylist"].tap()
        let nameField = app.textFields["Name your playlist"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.typeText("通勤精选")
        app.buttons["Create"].tap()
        XCTAssertTrue(app.staticTexts["通勤精选"].waitForExistence(timeout: 10))

        app.staticTexts["通勤精选"].tap()
        XCTAssertTrue(app.staticTexts["Local Playlists"].waitForExistence(timeout: 10))
        app.buttons["addPlaylistTracks"].tap()

        let addButton = app.buttons["addPlaylistSong-demo-7"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 10))
        addButton.tap()
        let queueHeader = app.staticTexts["Now Playing"]
        queueHeader.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))

        XCTAssertTrue(
            app.descendants(matching: .any)["songRow-demo-7"].waitForExistence(timeout: 10),
            "The selected song should appear in the local playlist"
        )
    }

    func testBottomTabsReturnToModuleHome() throws {
        XCTAssertTrue(app.buttons["homeQuickResume"].waitForExistence(timeout: 20))

        app.buttons["tab-playlists"].tap()
        let albums = app.descendants(matching: .any)["allAlbumsShortcut"]
        XCTAssertTrue(albums.waitForExistence(timeout: 10))
        albums.tap()
        let album = app.buttons["allAlbum-夜航"]
        XCTAssertTrue(album.waitForExistence(timeout: 10))
        album.tap()
        XCTAssertTrue(app.descendants(matching: .any)["songRow-demo-1"].waitForExistence(timeout: 10))

        app.buttons["tab-home"].tap()
        XCTAssertTrue(app.buttons["homeQuickResume"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["All Albums"].waitForNonExistence(timeout: 10))
        app.buttons["tab-playlists"].tap()
        XCTAssertTrue(albums.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["createPlaylistFromAlbum"].waitForNonExistence(timeout: 10))

        albums.tap()
        XCTAssertTrue(app.navigationBars["All Albums"].waitForExistence(timeout: 10))
        app.buttons["tab-playlists"].tap()
        XCTAssertTrue(albums.waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["All Albums"].waitForNonExistence(timeout: 10))

        app.buttons["tab-home"].tap()
        XCTAssertTrue(app.buttons["homeQuickResume"].waitForExistence(timeout: 10))
        openAllSongs()
        XCTAssertTrue(app.navigationBars["All songs"].waitForExistence(timeout: 10))
        app.buttons["tab-playlists"].tap()
        XCTAssertTrue(albums.waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars["All songs"].waitForNonExistence(timeout: 10))
    }

    func testHorizontalSwipesDoNotSwitchModules() throws {
        XCTAssertTrue(app.buttons["homeQuickResume"].waitForExistence(timeout: 20))
        for tab in ["home", "playlists", "favorites", "artists", "profile"] {
            app.buttons["tab-\(tab)"].tap()
            XCTAssertTrue(app.buttons["tab-\(tab)"].isSelected)
            swipeModule(left: true)
            XCTAssertTrue(app.buttons["tab-\(tab)"].isSelected)
            swipeModule(left: false)
            XCTAssertTrue(app.buttons["tab-\(tab)"].isSelected)
        }
    }

    func testRightEdgeSwipeReturnsToPreviousPage() throws {
        XCTAssertTrue(app.buttons["homeQuickResume"].waitForExistence(timeout: 20))
        openAllSongs()
        XCTAssertTrue(app.navigationBars["All songs"].waitForExistence(timeout: 10))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(
            app.descendants(matching: .any)["allAlbumsShortcut"].waitForExistence(timeout: 10)
        )
        XCTAssertFalse(app.navigationBars["All songs"].exists)
        XCTAssertTrue(app.buttons["tab-playlists"].isSelected)
    }

    func testVerticalScrollDoesNotSwitchModule() throws {
        XCTAssertTrue(app.buttons["homeQuickResume"].waitForExistence(timeout: 20))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        let end = start.withOffset(CGVector(dx: -45, dy: -220))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(app.buttons["tab-home"].isSelected)
    }

    func testLastSongClearsBottomChromeWhenScrolledToBottom() throws {
        assertLastSongClearsBottomChrome(snapshotName: "19-all-songs-bottom-clearance")
    }

    func testLastSongClearsBottomChromeWithMiniPlayer() throws {
        app.terminate()
        app.launchArguments = ["-demo", "-autoplay"] + englishLaunchArguments
        app.launch()
        XCTAssertTrue(
            app.descendants(matching: .any)["openPlayerButton"].waitForExistence(timeout: 20)
        )

        assertLastSongClearsBottomChrome(snapshotName: "20-all-songs-bottom-clearance-mini-player")
    }

    private func assertLastSongClearsBottomChrome(snapshotName: String) {
        XCTAssertTrue(app.buttons["homeQuickResume"].waitForExistence(timeout: 20))
        openAllSongs()
        XCTAssertTrue(app.navigationBars["All songs"].waitForExistence(timeout: 10))

        let lastSong = app.descendants(matching: .any)["songRow-demo-15"]
        for _ in 0..<6 {
            app.swipeUp()
        }

        XCTAssertTrue(lastSong.waitForExistence(timeout: 5))
        XCTAssertTrue(lastSong.isHittable, "The final row should not be covered by the global bottom chrome")
        XCTAssertLessThanOrEqual(
            lastSong.frame.maxY,
            app.buttons["tab-home"].frame.minY,
            "Scrollable content must end above the global bottom chrome"
        )
        let miniPlayerPlay = app.buttons["miniPlayerPlay"]
        if miniPlayerPlay.exists {
            XCTAssertLessThanOrEqual(
                lastSong.frame.maxY,
                miniPlayerPlay.frame.minY,
                "Scrollable content must end above the mini player"
            )
        }
        snap(snapshotName)
    }

    func testDetailSwipeDoesNotSwitchModule() throws {
        XCTAssertTrue(app.buttons["homeQuickResume"].waitForExistence(timeout: 20))
        app.buttons["tab-playlists"].tap()
        let playlist = app.descendants(matching: .any)["gridPlaylist-demo-playlist-1"]
        XCTAssertTrue(playlist.waitForExistence(timeout: 10))
        playlist.tap()
        XCTAssertTrue(app.staticTexts["深夜驾驶"].waitForExistence(timeout: 10))
        swipeModule(left: true)
        XCTAssertTrue(app.buttons["tab-playlists"].isSelected)
        XCTAssertTrue(app.staticTexts["深夜驾驶"].exists)
    }


    func testSupportedLanguagesAndEnglishFallback() throws {
        app.terminate()

        let cases: [(language: String, locale: String, banner: String, homeTab: String)] = [
            ("en", "en_US", "Original sample music, no NAS required", "Home"),
            ("zh-Hans", "zh_CN", "原创示例音乐，无需 NAS", "首页"),
            ("zh-Hant", "zh_TW", "原創示例音樂，無需 NAS", "首頁"),
            ("ja", "ja_JP", "オリジナルのサンプル音楽、NAS 不要", "ホーム"),
            ("ko", "ko_KR", "오리지널 샘플 음악, NAS 불필요", "홈"),
            ("es", "es_ES", "Música de ejemplo original, sin NAS", "Inicio"),
            ("fr", "fr_FR", "Original sample music, no NAS required", "Home"),
        ]

        for testCase in cases {
            app.launchArguments = [
                "-demo",
                "-AppleLanguages", "(\(testCase.language))",
                "-AppleLocale", testCase.locale,
            ]
            app.launch()

            XCTAssertTrue(
                app.staticTexts[testCase.banner].waitForExistence(timeout: 20),
                "Expected the \(testCase.language) demo banner"
            )
            XCTAssertEqual(
                app.buttons["tab-home"].label,
                testCase.homeTab,
                "Expected the \(testCase.language) Home tab label"
            )

            app.terminate()
        }
    }

    /// All songs is reached from the NAS library shortcut in the Playlists tab.
    private func openAllSongs() {
        app.buttons["tab-playlists"].tap()
        let shortcut = app.buttons["nasLibraryShortcut"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 10), "NAS library shortcut should exist")
        shortcut.tap()
        XCTAssertTrue(app.navigationBars["All songs"].waitForExistence(timeout: 10))
    }

    private func swipeModule(left: Bool) {
        // 使用顶部标题区域，避开横向推荐列表和底部控件。
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.85 : 0.15, dy: 0.18))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.15 : 0.85, dy: 0.18))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    func testTemporaryHomeScrollPerf() throws {
        app.terminate()
        app.launchArguments = ["-demo", "-autoplay"] + englishLaunchArguments
        app.launch()
        XCTAssertTrue(app.buttons["homeQuickResume"].waitForExistence(timeout: 20))
        sleep(2)
        let metric = XCTOSSignpostMetric.scrollingAndDecelerationMetric
        measure(metrics: [metric]) {
            app.swipeUp()
            app.swipeDown()
        }
    }

    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
