import Foundation
import SynoMusicCore

@main
struct SynoMusicProbe {
    static func main() async {
        do {
            try await run()
        } catch {
            FileHandle.standardError.write(Data("ERROR: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    static func run() async throws {
        let arguments = CommandLine.arguments
        guard arguments.count >= 4,
              let url = URL(string: arguments[1]),
              let host = url.host else {
            FileHandle.standardError.write(Data("usage: SynoMusicProbe http://127.0.0.1:18080 <account> <password>\n".utf8))
            exit(2)
        }
        let port = url.port ?? 80
        let account = arguments[2]
        let password = arguments[3]

        let configuration = ServerConfiguration(
            host: host,
            port: port,
            useHTTPS: url.scheme == "https",
            account: account,
            allowSelfSignedCertificates: false,
            library: "shared"
        )

        let client = SynologyClient()
        let auth = try await client.connect(configuration: configuration, password: password)
        print("LOGIN sid=\(auth.sid) token=\(auth.synoToken ?? "-")")

        let service = LiveMusicService(client: client)
        let page1 = try await service.fetchSongsPage(offset: 0, limit: 2)
        print("SONGS total=\(page1.total) page1=\(page1.songs.count) first=\(page1.songs.first?.title ?? "-")")
        let page2 = try await service.fetchSongsPage(offset: 2, limit: 2)
        print("SONGS page2=\(page2.songs.count)")
        let secondArtist = page1.songs.count > 1 ? page1.songs[1].artist : "-"
        let third = page2.songs.first
        print("ARTISTS first=\(page1.songs[0].artist) second=\(secondArtist) albumOnly=\(third?.artist ?? "-") effective=\(third?.unknownSafeArtist ?? "-")")

        let playlists = try await service.fetchPlaylists()
        print("PLAYLISTS count=\(playlists.count) first=\(playlists.first?.name ?? "-")")

        let playlistSongs = try await service.fetchPlaylistSongs(id: playlists[0].id)
        print("PLAYLIST_SONGS count=\(playlistSongs.count) first=\(playlistSongs.first?.title ?? "-")")

        let lyrics = try await service.fetchLyrics(for: page1.songs[0])
        print("LYRICS lines=\(lyrics?.lines.count ?? 0)")

        guard let coverURL = await service.coverURL(for: page1.songs[0]) else {
            throw ProbeError.failed("cover URL was nil")
        }
        let (coverData, coverResponse) = try await URLSession.shared.data(from: coverURL)
        let coverStatus = (coverResponse as? HTTPURLResponse)?.statusCode ?? -1
        print("COVER status=\(coverStatus) bytes=\(coverData.count)")
        guard coverStatus == 200, coverData.count > 24 else {
            throw ProbeError.failed("cover download failed")
        }

        let stream = try await service.streamSource(for: page1.songs[0])
        let (streamData, streamResponse) = try await URLSession.shared.data(from: stream.url)
        let streamStatus = (streamResponse as? HTTPURLResponse)?.statusCode ?? -1
        let isWave = streamData.count > 12 && String(data: streamData[0..<4], encoding: .ascii) == "RIFF"
        print("STREAM status=\(streamStatus) bytes=\(streamData.count) riff=\(isWave) sidParam=\(stream.url.absoluteString.contains("_sid="))")
        guard streamStatus == 200, isWave else {
            throw ProbeError.failed("stream download failed")
        }

        let server = await service.serverDescription()
        print("SERVER \(server ?? "-")")
        await client.disconnect()
        print("PROBE_OK")
    }
}

enum ProbeError: LocalizedError {
    case failed(String)
    var errorDescription: String? {
        switch self {
        case .failed(let message): return message
        }
    }
}
