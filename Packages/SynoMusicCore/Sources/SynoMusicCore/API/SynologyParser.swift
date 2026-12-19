import Foundation

public enum SynologyParser {
    // MARK: - API info / auth

    public static func parseAPIInfo(from data: JSONPayload) -> [String: SynologyAPIInfo] {
        guard let dictionary = data.dictionary else { return [:] }
        var result: [String: SynologyAPIInfo] = [:]
        for (key, value) in dictionary {
            let payload = JSONPayload(value)
            guard let path = payload["path"]?.string else { continue }
            result[key] = SynologyAPIInfo(
                path: path,
                minVersion: payload["minVersion"]?.int ?? 1,
                maxVersion: payload["maxVersion"]?.int ?? 1,
                requestFormat: payload["requestFormat"]?.string
            )
        }
        return result
    }

    public static func parseAuth(_ data: JSONPayload, account: String) throws -> AuthSession? {
        guard let dictionary = data.dictionary else { return nil }
        guard let sid = dictionary["sid"] as? String ?? (dictionary["sid"] as? NSNumber)?.stringValue else {
            return nil
        }
        let token = (dictionary["synotoken"] as? String)
            ?? (dictionary["syno_token"] as? String)
            ?? (data["synotoken"]?.string)
        return AuthSession(sid: sid, synoToken: token, account: account)
    }

    // MARK: - Songs

    public static func parseSongPage(_ data: JSONPayload) -> SongPage {
        let songs = parseSongs(data)
        let total = data["total"]?.int ?? data["count"]?.int ?? songs.count
        let offset = data["offset"]?.int ?? 0
        return SongPage(songs: songs, offset: offset, total: max(total, songs.count))
    }

    public static func parseSongs(_ data: JSONPayload) -> [Song] {
        func songs(in container: JSONPayload) -> [JSONPayload]? {
            if let array = container["songs"]?.array { return array }
            if let array = container["song"]?.array { return array }
            if let array = container["additional"]?["songs"]?.array { return array }
            if let array = container["additional"]?["song"]?.array { return array }
            return nil
        }

        var rawSongs: [JSONPayload] = []
        if let found = songs(in: data) {
            rawSongs = found
        }
        if rawSongs.isEmpty {
            for key in ["playlist", "result"] {
                if let container = data[key], let found = songs(in: container) {
                    rawSongs = found
                    break
                }
            }
        }
        if rawSongs.isEmpty, let playlists = data["playlists"]?.array {
            for playlist in playlists {
                if let found = songs(in: playlist) {
                    rawSongs = found
                    break
                }
            }
        }
        if rawSongs.isEmpty, let array = data.array {
            rawSongs = array
        }

        var seen = Set<String>()
        var songs: [Song] = []
        for raw in rawSongs {
            guard let song = parseSong(raw), !song.id.isEmpty else { continue }
            guard !seen.contains(song.id) else { continue }
            seen.insert(song.id)
            songs.append(song)
        }
        return songs
    }

    public static func parseSong(_ data: JSONPayload) -> Song? {
        guard let dictionary = data.dictionary else { return nil }
        let container = data
        let additional = container["additional"]
        let tag = additional?["song_tag"]
        let audio = additional?["song_audio"]
        let rating = additional?["song_rating"]

        let rawID = container.firstNonEmptyString("id")
            ?? (dictionary["id"] as? NSNumber)?.stringValue
            ?? container.firstNonEmptyString("song_id", "track_id")
        guard let id = rawID, !id.isEmpty else { return nil }

        let path = container.firstNonEmptyString("path", "file_path") ?? ""
        let pathExtension = (path as NSString).pathExtension.lowercased()
        let rawTitle = container.firstNonEmptyString("title", "name")
            ?? (path as NSString).lastPathComponent.replacingOccurrences(of: ".\(pathExtension)", with: "")
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)

        // Audio Station's canonical metadata lives in additional.song_tag.
        // Top-level fields are only a fallback: on some DSM builds they carry
        // the display/album artist rather than the track artist.
        let tagArtist = tag?.firstNonEmptyString("artist", "artist_name")
        let topArtist = container.firstNonEmptyString("artist", "artist_name")
        let tagAlbumArtist = tag?.firstNonEmptyString("album_artist", "albumartist")
        let topAlbumArtist = container.firstNonEmptyString("album_artist", "albumartist")
        let artist = tagArtist ?? tagAlbumArtist ?? topArtist ?? topAlbumArtist ?? ""
        let albumArtist = tagAlbumArtist ?? tagArtist ?? topAlbumArtist ?? topArtist ?? artist
        let album = tag?.firstNonEmptyString("album", "album_name")
            ?? container.firstNonEmptyString("album", "album_name")
            ?? ""

        var duration = container.firstDouble("duration")
            ?? audio?.firstDouble("duration", "length")
            ?? 0
        if duration > 10_000 { duration /= 1000 } // Some builds report milliseconds.
        var bitrate = audio?.firstInt("bitrate", "bit_rate") ?? container.firstInt("bitrate") ?? 0
        if bitrate > 10_000 { bitrate /= 1000 }

        var trackNumber = container.firstInt("track", "track_number") ?? tag?.firstInt("track", "track_number") ?? 0
        if trackNumber == 0, let rawTrack = tag?.firstNonEmptyString("track"), let parsed = Int(rawTrack.components(separatedBy: "/").first ?? "") {
            trackNumber = parsed
        }
        var discNumber = container.firstInt("disc", "disc_number") ?? tag?.firstInt("disc", "disc_number") ?? 0
        if discNumber == 0, let rawDisc = tag?.firstNonEmptyString("disc"), let parsed = Int(rawDisc.components(separatedBy: "/").first ?? "") {
            discNumber = parsed
        }

        let yearValue = container.firstInt("year") ?? tag?.firstInt("year")
        let genre = container.firstNonEmptyString("genre")
            ?? tag?.firstNonEmptyString("genre")
            ?? ""
        let codec = audio?.firstNonEmptyString("codec")
            ?? container.firstNonEmptyString("codec")
            ?? pathExtension
        let fileExtension = container.firstNonEmptyString("file_extension", "extension")
            ?? pathExtension
        let ratingValue = rating?.firstInt("rating")
            ?? container.firstInt("rating")
            ?? 0
        let coverID = container.firstNonEmptyString("cover_id", "cover")
            ?? tag?.firstNonEmptyString("cover_id")
            ?? id

        return Song(
            id: id,
            title: title,
            artist: artist,
            album: album,
            albumArtist: albumArtist,
            duration: max(0, duration),
            trackNumber: max(0, trackNumber),
            discNumber: max(0, discNumber),
            year: yearValue,
            genre: genre,
            fileExtension: fileExtension,
            bitrate: max(0, bitrate),
            codec: codec,
            rating: max(0, ratingValue),
            coverID: coverID
        )
    }

    // MARK: - Playlists

    public static func parsePlaylists(_ data: JSONPayload) -> [Playlist] {
        var rawPlaylists: [JSONPayload] = []
        if let array = data["playlists"]?.array {
            rawPlaylists = array
        } else if let array = data["playlist"]?.array {
            rawPlaylists = array
        } else if let single = data["playlist"], single.dictionary != nil {
            rawPlaylists = [single]
        } else if let array = data.array {
            rawPlaylists = array
        }

        var seen = Set<String>()
        return rawPlaylists.compactMap { raw -> Playlist? in
            guard let id = raw.firstNonEmptyString("id") ?? (raw.dictionary?["id"] as? NSNumber)?.stringValue,
                  !id.isEmpty else { return nil }
            guard !seen.contains(id) else { return nil }
            seen.insert(id)

            let name = raw.firstNonEmptyString("name", "title") ?? ""
            let count = raw.firstInt("song_count", "songs_count", "count", "total") ?? 0
            let isSmart = raw["is_smart"]?.bool == true
                || (raw.firstNonEmptyString("type")?.lowercased().contains("smart") ?? false)
            let cover = raw.firstNonEmptyString("cover_id", "cover_song_id")
            return Playlist(
                id: id,
                name: name,
                songCount: count,
                kind: isSmart ? .smart : .normal,
                coverSongID: cover
            )
        }
    }

    public static func parsePlaylistSongs(_ data: JSONPayload) -> [Song] {
        parseSongs(data)
    }

    // MARK: - Lyrics

    public static func parseLyrics(from data: JSONPayload) -> String? {
        if let text = data.value as? String {
            return text.isEmpty ? nil : text
        }
        if let playlist = data["playlist"] {
            if let lyrics = playlist.firstNonEmptyString("lyrics", "lyric") { return lyrics }
        }
        return data.firstNonEmptyString("lyrics", "lyric", "text")
    }
}
