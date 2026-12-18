import Foundation
import XCTest
@testable import SynoMusicCore

final class LocalizationTests: XCTestCase {
    func testLanguageResolutionUsesSupportedLocalizationsAndFallsBackToEnglish() {
        XCTAssertEqual(AppLanguage.resolve(preferredLocalizations: ["en-US"]), .english)
        XCTAssertEqual(AppLanguage.resolve(preferredLocalizations: ["zh-Hans-CN"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguage.resolve(preferredLocalizations: ["zh-CN"]), .simplifiedChinese)
        XCTAssertEqual(AppLanguage.resolve(preferredLocalizations: ["zh-Hant-TW"]), .traditionalChinese)
        XCTAssertEqual(AppLanguage.resolve(preferredLocalizations: ["zh-TW"]), .traditionalChinese)
        XCTAssertEqual(AppLanguage.resolve(preferredLocalizations: ["ja-JP"]), .japanese)
        XCTAssertEqual(AppLanguage.resolve(preferredLocalizations: ["ko-KR"]), .korean)
        XCTAssertEqual(AppLanguage.resolve(preferredLocalizations: ["es-419"]), .spanish)
        XCTAssertEqual(AppLanguage.resolve(preferredLocalizations: ["fr-FR"]), .english)
        XCTAssertEqual(AppLanguage.resolve(preferredLocalizations: ["fr-FR", "es-ES"]), .spanish)
        XCTAssertEqual(AppLanguage.resolve(preferredLocalizations: []), .english)
    }

    func testLanguageLocaleKeepsRegionAndAddsScript() {
        let region = Locale(identifier: "en_US")
        let traditional = AppLanguage.traditionalChinese.locale(preserving: region)
        XCTAssertEqual(traditional.language.languageCode?.identifier, "zh")
        XCTAssertEqual(traditional.language.script?.identifier, "Hant")
        XCTAssertEqual(traditional.region?.identifier, "US")

        let japanese = AppLanguage.japanese.locale(preserving: region)
        XCTAssertEqual(japanese.language.languageCode?.identifier, "ja")
        XCTAssertEqual(japanese.region?.identifier, "US")
    }

    func testDateFormattingUsesTheProvidedLocale() {
        let calendar = Calendar(identifier: .gregorian)
        let date = calendar.date(from: DateComponents(year: 2024, month: 3, day: 5, hour: 12))
        let now = calendar.date(from: DateComponents(year: 2030, month: 1, day: 1, hour: 12))
        let dateValue = try! XCTUnwrap(date)
        let nowValue = try! XCTUnwrap(now)

        let english = DateFormatting.relativeDay(
            dateValue,
            now: nowValue,
            locale: Locale(identifier: "en_US")
        )
        let japanese = DateFormatting.relativeDay(
            dateValue,
            now: nowValue,
            locale: Locale(identifier: "ja_JP")
        )
        XCTAssertTrue(english.contains("Mar"))
        XCTAssertTrue(japanese.contains("3月"))
        XCTAssertNotEqual(english, japanese)
    }

    func testRelativeDayAndGreetingUseLocalizedStrings() {
        let now = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now)!
        XCTAssertEqual(
            DateFormatting.relativeDay(now, now: now),
            String(localized: "Today", bundle: .module)
        )
        XCTAssertEqual(
            DateFormatting.relativeDay(yesterday, now: now),
            String(localized: "Yesterday", bundle: .module)
        )

        func hour(_ value: Int) -> Date {
            Calendar(identifier: .gregorian).date(
                from: DateComponents(year: 2024, month: 1, day: 1, hour: value)
            )!
        }
        XCTAssertEqual(DateFormatting.greeting(now: hour(6)), String(localized: "Good morning", bundle: .module))
        XCTAssertEqual(DateFormatting.greeting(now: hour(13)), String(localized: "Good afternoon", bundle: .module))
        XCTAssertEqual(DateFormatting.greeting(now: hour(19)), String(localized: "Good evening", bundle: .module))
        XCTAssertEqual(DateFormatting.greeting(now: hour(23)), String(localized: "It's late", bundle: .module))
    }

    func testTotalDurationUsesLocalePluralRules() {
        let english = Locale(identifier: "en_US")
        let spanish = Locale(identifier: "es_ES")
        XCTAssertEqual(TimeFormatting.totalDuration(0, locale: english), "0 minutes")
        XCTAssertTrue(TimeFormatting.totalDuration(60, locale: english).contains("1 minute"))
        XCTAssertFalse(TimeFormatting.totalDuration(60, locale: english).contains("minutes"))
        XCTAssertTrue(TimeFormatting.totalDuration(300, locale: english).contains("5 minutes"))
        XCTAssertTrue(TimeFormatting.totalDuration(60, locale: spanish).contains("1 minuto"))
        XCTAssertFalse(TimeFormatting.totalDuration(60, locale: spanish).contains("minutos"))
    }

    func testUnknownDisplayFallbacksComeFromTheCatalogAndIdentityIsStable() {
        let song = Song(id: "x", title: "", artist: "", album: "", albumArtist: "")
        XCTAssertEqual(song.unknownSafeTitle, String(localized: "Unknown Song", bundle: .module))
        XCTAssertEqual(song.unknownSafeArtist, String(localized: "Unknown Artist", bundle: .module))
        XCTAssertEqual(song.unknownSafeAlbum, String(localized: "Unknown Album", bundle: .module))
        XCTAssertEqual(song.artistKey, Song.unknownArtistKey)
        XCTAssertEqual(song.albumKey, Album.unknownKey)

        let playlist = Playlist(id: "p", name: "", songCount: 0)
        XCTAssertEqual(playlist.displayName, String(localized: "Untitled Playlist", bundle: .module))

        let unknownA = Song(id: "a", title: "A", artist: "", album: "One", albumArtist: "")
        let unknownB = Song(id: "b", title: "B", artist: "", album: "Two", albumArtist: "")
        let artists = LibraryIndex.artists(from: [unknownA, unknownB])
        XCTAssertEqual(artists.count, 1)
        XCTAssertEqual(artists.first?.id, Song.unknownArtistKey)
        XCTAssertEqual(artists.first?.name, Song.unknownArtistName)
    }
}
