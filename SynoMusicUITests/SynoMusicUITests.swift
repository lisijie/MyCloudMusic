import XCTest

final class SynoMusicUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.launch()
    }

    override func tearDownWithError() throws {
        app = nil
    }

    func testDemoBrowsePlayAndManage() throws {
        XCTAssertTrue(app.staticTexts["每日推荐"].waitForExistence(timeout: 20), "Home screen should load in demo mode")
        snap("01-home")

        // Search
        app.buttons["homeSearch"].tap()
        let searchField = app.textFields["searchField"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 10))
        searchField.tap()
        searchField.typeText("Midnight\n")
        XCTAssertTrue(app.descendants(matching: .any)["songRow-demo-7"].waitForExistence(timeout: 10))
        sleep(1)
        snap("08-search")
        app.buttons["取消"].tap()

        // Playlists tab
        app.buttons["tab-playlists"].tap()
        XCTAssertTrue(app.staticTexts["我的歌单"].waitForExistence(timeout: 10))
        snap("02-playlists")

        let allAlbums = app.descendants(matching: .any)["allAlbumsShortcut"]
        XCTAssertTrue(allAlbums.waitForExistence(timeout: 5))
        allAlbums.tap()
        XCTAssertTrue(app.staticTexts["按专辑整理的全部音乐"].waitForExistence(timeout: 10))
        let nightAlbum = app.buttons["allAlbum-晚风电台|夜航"]
        XCTAssertTrue(nightAlbum.waitForExistence(timeout: 10))
        nightAlbum.tap()
        XCTAssertTrue(app.staticTexts["播放全部"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["songRow-demo-1"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["播放全部"].exists)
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
        XCTAssertTrue(app.buttons["暂停"].waitForExistence(timeout: 25), "Demo audio should start playing")
        snap("05-player")

        app.descendants(matching: .any)["lyricsToggle"].firstMatch.tap()
        sleep(1)
        XCTAssertTrue(app.staticTexts["Headlights carve the empty road"].waitForExistence(timeout: 8), "Lyrics should load from the service")
        snap("06-lyrics")

        app.descendants(matching: .any)["queueButton"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["播放队列"].waitForExistence(timeout: 10))
        snap("07-queue")
        app.buttons["完成"].tap()

        app.descendants(matching: .any)["playerClose"].firstMatch.tap()
        XCTAssertTrue(app.buttons["tab-favorites"].waitForExistence(timeout: 10))

        // Favorites
        app.buttons["tab-favorites"].tap()
        XCTAssertTrue(app.staticTexts["我喜欢的音乐"].waitForExistence(timeout: 10))
        snap("09-favorites")

        // Artists
        app.buttons["tab-artists"].tap()
        XCTAssertTrue(app.staticTexts["歌手"].waitForExistence(timeout: 10))
        snap("10-artists")
        app.swipeUp()
        let artistRow = app.descendants(matching: .any)["artistRow-晚风电台"]
        if artistRow.waitForExistence(timeout: 5) {
            artistRow.tap()
            XCTAssertTrue(app.staticTexts["热门歌曲"].waitForExistence(timeout: 10))
            snap("11-artist-detail")
            app.navigationBars.buttons.firstMatch.tap()
        }

        // Profile + login
        app.buttons["tab-profile"].tap()
        XCTAssertTrue(app.staticTexts["我的"].waitForExistence(timeout: 10))
        snap("12-profile")
        app.swipeUp()
        app.buttons["serverRow"].tap()
        XCTAssertTrue(app.staticTexts["连接你的音乐库"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.textFields["quickConnectID"].waitForExistence(timeout: 10))
        snap("13-login")
        app.buttons["取消"].tap()
    }

    func testOnboardingFlow() throws {
        app.terminate()
        app.launchArguments = ["-reset"]
        app.launch()
        XCTAssertTrue(app.buttons["连接我的群晖"].waitForExistence(timeout: 15), "Welcome screen should appear")
        snap("14-welcome")
        app.buttons["连接我的群晖"].tap()
        XCTAssertTrue(app.staticTexts["连接你的音乐库"].waitForExistence(timeout: 10), "Login sheet should appear")
        XCTAssertTrue(app.textFields["quickConnectID"].waitForExistence(timeout: 10), "QuickConnect ID should be the default connection method")
        snap("15-login")
        app.buttons["取消"].tap()
    }

    func testFavoritesFirstScreen() throws {
        XCTAssertTrue(app.staticTexts["每日推荐"].waitForExistence(timeout: 20))
        app.buttons["tab-favorites"].tap()
        XCTAssertTrue(app.staticTexts["我喜欢的音乐"].waitForExistence(timeout: 10))
        snap("01-favorites")
    }

    func testAllSongsShowsArtistArtworkFallback() throws {
        XCTAssertTrue(app.staticTexts["每日推荐"].waitForExistence(timeout: 20))
        app.staticTexts["全部歌曲"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["全部歌曲"].waitForExistence(timeout: 10))
        XCTAssertTrue(
            app.descendants(matching: .any)["songRow-demo-1"].waitForExistence(timeout: 10)
        )
        snap("16-all-songs-artist-artwork")
    }

    func testMiniPlayerUsesSharedSongArtwork() throws {
        app.terminate()
        app.launchArguments = ["-demo", "-autoplay"]
        app.launch()

        XCTAssertTrue(
            app.descendants(matching: .any)["openPlayerButton"].waitForExistence(timeout: 20)
        )
        snap("17-mini-player-shared-artwork")
    }

    func testArtistListUsesSharedAvatarFallback() throws {
        XCTAssertTrue(app.staticTexts["每日推荐"].waitForExistence(timeout: 20))
        app.buttons["tab-artists"].tap()
        XCTAssertTrue(app.staticTexts["歌手"].waitForExistence(timeout: 10))

        let artistRow = app.descendants(matching: .any)["artistRow-晚风电台"]
        if !artistRow.waitForExistence(timeout: 3) {
            app.swipeUp()
        }
        XCTAssertTrue(artistRow.waitForExistence(timeout: 10))
        snap("18-artist-list-shared-avatars")
    }

    func testPlayerSwipesBetweenTracks() throws {
        app.terminate()
        app.launchArguments = ["-demo", "-autoplay", "-openPlayer"]
        app.launch()

        XCTAssertTrue(app.descendants(matching: .any)["playPauseButton"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Midnight Drive"].waitForExistence(timeout: 10))

        app.swipeLeft()
        XCTAssertTrue(app.staticTexts["Chrome Hearts"].waitForExistence(timeout: 10))

        app.swipeRight()
        XCTAssertTrue(app.staticTexts["Midnight Drive"].waitForExistence(timeout: 10))
    }

    func testHomeAlbumRecommendationOpensAllAlbums() throws {
        XCTAssertTrue(app.staticTexts["每日推荐"].waitForExistence(timeout: 20))
        app.buttons["homeAllAlbums"].tap()
        XCTAssertTrue(app.navigationBars["所有专辑"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["按专辑整理的全部音乐"].waitForExistence(timeout: 10))
    }

    func testHomeRecentPlaybackOpensSongList() throws {
        XCTAssertTrue(app.staticTexts["每日推荐"].waitForExistence(timeout: 20))
        app.buttons["homeRecentSongs"].tap()
        XCTAssertTrue(app.navigationBars["最近播放"].waitForExistence(timeout: 10))

        let recentSong = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "songRow-"))
            .firstMatch
        XCTAssertTrue(recentSong.waitForExistence(timeout: 10))
    }

    func testCreateLocalPlaylistAndAddSong() throws {
        app.terminate()
        app.launchArguments = ["-reset", "-demo"]
        app.launch()

        XCTAssertTrue(app.staticTexts["每日推荐"].waitForExistence(timeout: 20))
        app.buttons["tab-playlists"].tap()
        XCTAssertTrue(app.staticTexts["我的歌单"].waitForExistence(timeout: 10))

        app.buttons["createPlaylist"].tap()
        let nameField = app.textFields["给歌单取个名字"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.typeText("通勤精选")
        app.buttons["创建"].tap()
        XCTAssertTrue(app.staticTexts["通勤精选"].waitForExistence(timeout: 10))

        app.staticTexts["通勤精选"].tap()
        XCTAssertTrue(app.staticTexts["自建歌单"].waitForExistence(timeout: 10))
        app.buttons["addPlaylistTracks"].tap()

        let addButton = app.buttons["addPlaylistSong-demo-7"]
        XCTAssertTrue(addButton.waitForExistence(timeout: 10))
        addButton.tap()
        app.buttons["完成"].tap()

        XCTAssertTrue(
            app.descendants(matching: .any)["songRow-demo-7"].waitForExistence(timeout: 10),
            "The selected song should appear in the local playlist"
        )
    }

    func testModuleSwipeNavigationAndBoundaries() throws {
        XCTAssertTrue(app.staticTexts["每日推荐"].waitForExistence(timeout: 20))
        swipeModule(left: false)
        XCTAssertTrue(app.buttons["tab-home"].isSelected)

        for tab in ["playlists", "favorites", "artists", "profile"] {
            swipeModule(left: true)
            XCTAssertTrue(app.buttons["tab-\(tab)"].isSelected)
        }
        swipeModule(left: true)
        XCTAssertTrue(app.buttons["tab-profile"].isSelected)

        for tab in ["artists", "favorites", "playlists", "home"] {
            swipeModule(left: false)
            XCTAssertTrue(app.buttons["tab-\(tab)"].isSelected)
        }
    }

    func testShortSwipeOverScrollableContentSwitchesModule() throws {
        XCTAssertTrue(app.staticTexts["每日推荐"].waitForExistence(timeout: 20))
        app.buttons["tab-favorites"].tap()
        XCTAssertTrue(app.staticTexts["我喜欢的音乐"].waitForExistence(timeout: 10))

        // A deliberate short drag over the scroll view should work without a long, fast fling.
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.55))
        let end = start.withOffset(CGVector(dx: -72, dy: 8))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(app.buttons["tab-artists"].isSelected)

        let reverseStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.55))
        let reverseEnd = reverseStart.withOffset(CGVector(dx: 72, dy: -8))
        reverseStart.press(forDuration: 0.05, thenDragTo: reverseEnd, withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(app.buttons["tab-favorites"].isSelected)
    }

    func testSwipeReleaseCommitsAfterSpringBack() throws {
        XCTAssertTrue(app.staticTexts["每日推荐"].waitForExistence(timeout: 20))
        app.buttons["tab-favorites"].tap()
        XCTAssertTrue(app.staticTexts["我喜欢的音乐"].waitForExistence(timeout: 10))

        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.55))
        // Below threshold: return to the same card, then allow the next gesture to commit.
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -15, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(app.buttons["tab-favorites"].isSelected)

        for _ in 0..<3 {
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -90, dy: 0)),
                        withVelocity: .slow, thenHoldForDuration: 0.2)
            let artistsSelected = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "isSelected == true"), object: app.buttons["tab-artists"])
            XCTAssertEqual(XCTWaiter.wait(for: [artistsSelected], timeout: 3), .completed)

            let reverse = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.55))
            reverse.press(forDuration: 0.05, thenDragTo: reverse.withOffset(CGVector(dx: 90, dy: 0)),
                          withVelocity: .slow, thenHoldForDuration: 0.2)
            let favoritesSelected = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "isSelected == true"), object: app.buttons["tab-favorites"])
            XCTAssertEqual(XCTWaiter.wait(for: [favoritesSelected], timeout: 3), .completed)
        }
    }

    func testSwipeStartingOnButtonDoesNotActivateIt() throws {
        XCTAssertTrue(app.staticTexts["每日推荐"].waitForExistence(timeout: 20))
        let search = app.buttons["homeSearch"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))

        // Stay within the wide search button on release, even when the card moves.
        let start = search.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -90, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(app.buttons["tab-playlists"].isSelected)
        XCTAssertFalse(app.textFields["searchField"].exists)

        app.buttons["tab-home"].tap()
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: search)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 3), .completed)

        // A drag that springs back must suppress its release too.
        let shortStart = search.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5))
        shortStart.press(forDuration: 0.05, thenDragTo: shortStart.withOffset(CGVector(dx: -25, dy: 0)),
                         withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(app.buttons["tab-home"].isSelected)
        XCTAssertFalse(app.textFields["searchField"].exists)

        let restored = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: search)
        XCTAssertEqual(XCTWaiter.wait(for: [restored], timeout: 3), .completed)
        search.tap()
        XCTAssertTrue(app.textFields["searchField"].waitForExistence(timeout: 5))
    }

    func testVerticalScrollDoesNotSwitchModule() throws {
        XCTAssertTrue(app.staticTexts["每日推荐"].waitForExistence(timeout: 20))
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
        let end = start.withOffset(CGVector(dx: -45, dy: -220))
        start.press(forDuration: 0.05, thenDragTo: end)
        XCTAssertTrue(app.buttons["tab-home"].isSelected)
    }

    func testDetailSwipeDoesNotSwitchModule() throws {
        XCTAssertTrue(app.staticTexts["每日推荐"].waitForExistence(timeout: 20))
        app.buttons["tab-playlists"].tap()
        let playlist = app.descendants(matching: .any)["gridPlaylist-demo-playlist-1"]
        XCTAssertTrue(playlist.waitForExistence(timeout: 10))
        playlist.tap()
        XCTAssertTrue(app.staticTexts["深夜驾驶"].waitForExistence(timeout: 10))
        swipeModule(left: true)
        XCTAssertTrue(app.buttons["tab-playlists"].isSelected)
        XCTAssertTrue(app.staticTexts["深夜驾驶"].exists)
    }

    private func swipeModule(left: Bool) {
        // Use the header region, away from horizontal recommendation carousels and bottom controls.
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.85 : 0.15, dy: 0.18))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: left ? 0.15 : 0.85, dy: 0.18))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    private func snap(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
