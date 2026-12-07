import Foundation

public struct SynologyAPIInfo: Codable, Hashable, Sendable {
    public var path: String
    public var minVersion: Int
    public var maxVersion: Int
    public var requestFormat: String?

    public init(path: String, minVersion: Int = 1, maxVersion: Int = 1, requestFormat: String? = nil) {
        self.path = path
        self.minVersion = minVersion
        self.maxVersion = maxVersion
        self.requestFormat = requestFormat
    }
}

public enum AudioStationAPI {
    public static let auth = "SYNO.API.Auth"
    public static let apiInfo = "SYNO.API.Info"
    public static let song = "SYNO.AudioStation.Song"
    public static let playlist = "SYNO.AudioStation.Playlist"
    public static let cover = "SYNO.AudioStation.Cover"
    public static let stream = "SYNO.AudioStation.Stream"
    public static let lyrics = "SYNO.AudioStation.Lyrics"
    public static let info = "SYNO.AudioStation.Info"

    public static let songPath = "AudioStation/song.cgi"
    public static let playlistPath = "AudioStation/playlist.cgi"
    public static let coverPath = "AudioStation/cover.cgi"
    public static let streamPath = "AudioStation/stream.cgi"
    public static let lyricsPath = "AudioStation/lyrics.cgi"
    public static let infoPath = "AudioStation/info.cgi"

    public static let discoverList = [
        auth, apiInfo, song, playlist, cover, stream, lyrics, info
    ].joined(separator: ",")
}

/// Known default versions. The client clamps these against the versions the
/// NAS reports in `SYNO.API.Info`.
public enum AudioStationDefaults {
    public static let songVersion = 3
    public static let playlistVersion = 3
    public static let coverVersion = 3
    public static let streamVersion = 2
    public static let lyricsVersion = 2
    public static let infoVersion = 2
    public static let authVersion = 6
}
