import Foundation

/// Ordered artwork sources for a song row.
///
/// Audio Station exposes embedded song art separately from album and artist
/// images, so callers can preserve the intended fallback order instead of
/// treating every cover URL as equivalent.
public enum SongArtworkSource: Codable, Hashable, Sendable {
    case song(id: String)
    case album(name: String, artist: String)
    case artist(name: String)
}

/// A track that lives in the Synology Audio Station library (or in Demo mode).
public struct Song: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var artist: String
    public var album: String
    public var albumArtist: String
    public var duration: TimeInterval
    public var trackNumber: Int
    public var discNumber: Int
    public var year: Int?
    public var genre: String
    public var fileExtension: String
    public var bitrate: Int
    public var codec: String
    public var rating: Int
    /// The Audio Station song id used for cover art. Usually `id`.
    public var coverID: String?
    /// Local-only demo asset, when playback should not hit the NAS.
    public var localAssetName: String?
    public var addedAt: Date?

    public init(
        id: String,
        title: String,
        artist: String,
        album: String,
        albumArtist: String? = nil,
        duration: TimeInterval = 0,
        trackNumber: Int = 0,
        discNumber: Int = 0,
        year: Int? = nil,
        genre: String = "",
        fileExtension: String = "",
        bitrate: Int = 0,
        codec: String = "",
        rating: Int = 0,
        coverID: String? = nil,
        localAssetName: String? = nil,
        addedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.album = album
        self.albumArtist = albumArtist ?? artist
        self.duration = duration
        self.trackNumber = trackNumber
        self.discNumber = discNumber
        self.year = year
        self.genre = genre
        self.fileExtension = fileExtension
        self.bitrate = bitrate
        self.codec = codec
        self.rating = rating
        self.coverID = coverID
        self.localAssetName = localAssetName
        self.addedAt = addedAt
    }

    /// Stable identity for songs without artist metadata. Display labels are
    /// localized separately so grouping never depends on the UI language.
    public static let unknownArtistKey = "\u{0}unknown-artist"

    public static var unknownArtistName: String {
        String(localized: "Unknown Artist", bundle: .module, locale: AppLocalization.locale(for: .module))
    }

    public var unknownSafeTitle: String {
        title.isEmpty
            ? String(localized: "Unknown Song", bundle: .module, locale: AppLocalization.locale(for: .module))
            : title
    }

    public var unknownSafeAlbum: String {
        let name = album.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty
            ? String(localized: "Unknown Album", bundle: .module, locale: AppLocalization.locale(for: .module))
            : name
    }

    /// Some libraries only fill in album_artist. Use it rather than dropping
    /// the song from the artist browser.
    public var effectiveArtist: String {
        let primary = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        if !primary.isEmpty { return primary }
        return albumArtist.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var unknownSafeArtist: String {
        let value = effectiveArtist
        return value.isEmpty ? Self.unknownArtistName : value
    }

    /// Stable key used for grouping songs by artist. Unlike `unknownSafeArtist`
    /// this never depends on the current UI language.
    public var artistKey: String {
        let value = effectiveArtist
        return value.isEmpty ? Self.unknownArtistKey : value.lowercased()
    }

    public func matchesArtist(named name: String) -> Bool {
        let needle = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return false }
        if needle == Self.unknownArtistName, effectiveArtist.isEmpty {
            return true
        }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        let candidates = [artist, albumArtist, effectiveArtist]
        return candidates.contains {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
                .compare(needle, options: options) == .orderedSame
        }
    }

    /// Stable key shared by songs of the same album.
    public var albumKey: String {
        let name = album.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? Album.unknownKey : Album.key(forName: name)
    }

    public var durationText: String { TimeFormatting.duration(duration) }

    public var qualityBadge: String? {
        if bitrate >= 900 { return String(localized: "Lossless", bundle: .module, locale: AppLocalization.locale(for: .module)) }
        if bitrate >= 320 { return "HQ" }
        if bitrate > 0 { return "\(bitrate)k" }
        return nil
    }

    public var isLikelyLossless: Bool {
        bitrate >= 900 || ["flac", "alac", "wav", "aiff", "ape", "dsf"].contains(fileExtension.lowercased())
    }

    /// Formats that iOS AVFoundation cannot decode reliably. Audio Station can
    /// transcode these for streaming, while handing the raw file to AVPlayer
    /// would fail before playback starts.
    public var requiresServerTranscoding: Bool {
        let values = [fileExtension, codec]
            .map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                    .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            }
        let unsupported: Set<String> = [
            "ape", "wma", "asf", "wv", "dsf", "dff",
            "rm", "rmvb", "mid", "midi", "ogg", "opus", "mka"
        ]
        return values.contains { unsupported.contains($0) }
    }
}

extension Song {
    /// Artwork lookup order used by the "All Songs" list:
    /// embedded song art, album cover, then the artist's photo.
    public var artworkSources: [SongArtworkSource] {
        var sources: [SongArtworkSource] = []

        let songIDs = [id, coverID ?? ""]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        for songID in songIDs where !sources.contains(.song(id: songID)) {
            sources.append(.song(id: songID))
        }

        let albumName = album.trimmingCharacters(in: .whitespacesAndNewlines)
        if !albumName.isEmpty {
            let albumOwner = albumArtist.trimmingCharacters(in: .whitespacesAndNewlines)
            sources.append(
                .album(
                    name: albumName,
                    artist: albumOwner.isEmpty ? effectiveArtist : albumOwner
                )
            )
        }

        let artistName = effectiveArtist.trimmingCharacters(in: .whitespacesAndNewlines)
        if !artistName.isEmpty {
            sources.append(.artist(name: artistName))
        }
        return sources
    }

    /// Key used to collapse the same recording that appears in more than one
    /// library folder. Folder paths are not part of the song metadata, so two
    /// copies of a file usually differ only by their Audio Station id.
    /// Returns `nil` for untitled entries so distinct files without tags stay
    /// visible instead of collapsing into one placeholder row.
    public var duplicateKey: String? {
        let normalizedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedTitle.isEmpty else { return nil }
        let normalizedArtist = effectiveArtist
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let normalizedAlbum = album
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let seconds = Int(duration.rounded())
        return [
            normalizedTitle,
            normalizedArtist,
            normalizedAlbum,
            String(discNumber),
            String(trackNumber),
            String(seconds)
        ].joined(separator: "\u{1F}")
    }

    /// Filter helper used by the inline search on long lists.
    public func matches(_ keyword: String) -> Bool {
        let needle = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return true }
        return title.lowercased().contains(needle)
            || artist.lowercased().contains(needle)
            || album.lowercased().contains(needle)
            || albumArtist.lowercased().contains(needle)
            || effectiveArtist.lowercased().contains(needle)
            || genre.lowercased().contains(needle)
    }
}
