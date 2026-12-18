import Foundation

/// Synthesizes short, original ambient loops into WAV files so Demo mode has
/// real, seekable audio without bundling copyrighted music.
public enum DemoAudioFactory {
    public static let sampleRate = 22_050

    public static func audioURL(for song: Song, directory: URL? = nil) throws -> URL {
        let directory = try directory ?? defaultDirectory()
        let safeID = song.id.replacingOccurrences(of: "/", with: "-")
        let url = directory.appendingPathComponent("\(safeID).wav")
        if FileManager.default.fileExists(atPath: url.path),
           let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attributes[.size] as? Int, size > 44 {
            return url
        }
        let duration = min(max(song.duration, 30), 180)
        let data = try renderWAV(seed: song.visualSeed, duration: duration)
        try data.write(to: url, options: .atomic)
        return url
    }

    public static func defaultDirectory() throws -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let directory = base.appendingPathComponent("SynoMusic/DemoAudio", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    // MARK: - Synthesis

    public static func renderWAV(seed: UInt64, duration: TimeInterval) throws -> Data {
        let totalSamples = max(1, Int(duration * Double(sampleRate)))
        var samples = [Int16]()
        samples.reserveCapacity(totalSamples)

        var generator = SeededGenerator(seed: seed)
        let scale: [Int] = (seed & 1 == 0) ? [0, 2, 4, 7, 9] : [0, 3, 5, 7, 10]
        let bassNote = scale[Int(generator.next() % UInt64(scale.count))]
        let progression: [[Int]] = [
            [0, 4, 7, 11],
            [9, 12, 16, 19],
            [5, 9, 12, 16],
            [7, 11, 14, 17]
        ]
        let chordDuration = 4.0
        let beatDuration = 0.42
        let arpPattern = (0..<16).map { _ in Int(generator.next() % UInt64(scale.count)) }
        let baseFrequency = 196.0 * pow(2.0, Double(bassNote) / 12.0)

        for index in 0..<totalSamples {
            let time = Double(index) / Double(sampleRate)
            let chordIndex = Int(time / chordDuration) % progression.count
            let chord = progression[chordIndex]
            let chordPhase = (time.truncatingRemainder(dividingBy: chordDuration)) / chordDuration

            // Soft pad with an envelope that fades at chord boundaries.
            let padEnvelope = sin(.pi * chordPhase)
            var pad = 0.0
            for (voice, semitone) in chord.enumerated() {
                let frequency = baseFrequency * pow(2.0, Double(semitone) / 12.0)
                let detune = 1.0 + Double(voice) * 0.0015
                pad += sin(2 * .pi * frequency * detune * time) * (0.10 - Double(voice) * 0.012)
            }
            pad *= padEnvelope

            // Plucked arpeggio over the chord.
            let step = Int(time / beatDuration)
            let local = time.truncatingRemainder(dividingBy: beatDuration)
            let scaleNote = scale[arpPattern[step % arpPattern.count]]
            let chordTone = chord[(step / 2) % chord.count]
            let melodyFrequency = baseFrequency * 2 * pow(2.0, Double(scaleNote + chordTone) / 12.0)
            let pluckEnvelope = exp(-4.5 * local) * min(1.0, local / 0.01)
            let pluck = sin(2 * .pi * melodyFrequency * time) * pluckEnvelope * 0.13

            // Bass pulse once per chord.
            let bassFrequency = baseFrequency / 2
            let bassEnvelope = exp(-1.6 * (time.truncatingRemainder(dividingBy: chordDuration)))
            let bass = sin(2 * .pi * bassFrequency * time) * bassEnvelope * 0.11

            // A very quiet high shimmer, deterministic per track.
            let shimmerFrequency = baseFrequency * 8 * (1.0 + Double(seed % 5) * 0.01)
            let shimmer = sin(2 * .pi * shimmerFrequency * time + 0.7) * 0.008

            var value = pad + pluck + bass + shimmer
            let fadeIn = min(1.0, time / 1.2)
            let fadeOut = min(1.0, (duration - time) / 1.5)
            value *= max(0, min(fadeIn, fadeOut))
            value = max(-0.9, min(0.9, value))
            samples.append(Int16(value * Double(Int16.max) * 0.85))
        }

        return wavData(samples: samples)
    }

    private static func wavData(samples: [Int16]) -> Data {
        let channels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let byteRate = UInt32(sampleRate) * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign = channels * (bitsPerSample / 8)
        let dataSize = UInt32(samples.count * 2)

        var data = Data(capacity: 44 + Int(dataSize))
        data.append(contentsOf: Array("RIFF".utf8))
        data.append(littleEndian: UInt32(36 + dataSize))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        data.append(littleEndian: UInt32(16))
        data.append(littleEndian: UInt16(1)) // PCM
        data.append(littleEndian: channels)
        data.append(littleEndian: UInt32(sampleRate))
        data.append(littleEndian: byteRate)
        data.append(littleEndian: blockAlign)
        data.append(littleEndian: bitsPerSample)
        data.append(contentsOf: Array("data".utf8))
        data.append(littleEndian: dataSize)
        samples.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            base.withMemoryRebound(to: UInt8.self, capacity: buffer.count * 2) { bytes in
                data.append(bytes, count: buffer.count * 2)
            }
        }
        return data
    }
}

private extension Data {
    mutating func append<T: FixedWidthInteger>(littleEndian value: T) {
        var value = value.littleEndian
        Swift.withUnsafeBytes(of: &value) { bytes in
            append(contentsOf: bytes)
        }
    }
}

public actor DemoMusicService: MusicService {
    public nonisolated var isDemo: Bool { true }

    private let songs: [Song]
    private let playlists: [Playlist]
    private let playlistSongs: [String: [String]]

    public init(
        songs: [Song] = DemoContent.songs,
        playlists: [Playlist] = DemoContent.playlists,
        playlistSongs: [String: [String]] = DemoContent.playlistSongs
    ) {
        self.songs = songs
        self.playlists = playlists
        self.playlistSongs = playlistSongs
    }

    public func fetchSongsPage(offset: Int, limit: Int) async throws -> SongPage {
        let start = max(0, offset)
        let end = min(songs.count, start + max(1, limit))
        guard start < songs.count else { return SongPage(songs: [], offset: start, total: songs.count) }
        return SongPage(songs: Array(songs[start..<end]), offset: start, total: songs.count)
    }

    public func fetchPlaylists() async throws -> [Playlist] {
        playlists
    }

    public func fetchPlaylistSongs(id: String) async throws -> [Song] {
        let ids = playlistSongs[id] ?? []
        let byID = Dictionary(uniqueKeysWithValues: songs.map { ($0.id, $0) })
        return ids.compactMap { byID[$0] }
    }

    public func fetchLyrics(for song: Song) async throws -> Lyrics? {
        DemoContent.lyrics(for: song)
    }

    public func coverURL(for song: Song) async -> URL? { nil }

    public func streamSource(for song: Song) async throws -> StreamSource {
        do {
            let url = try DemoAudioFactory.audioURL(for: song)
            return StreamSource(url: url)
        } catch {
            throw SynologyError.transport(String(localized: "Failed to generate demo audio: \(error.localizedDescription)", bundle: .module, locale: AppLocalization.locale(for: .module)))
        }
    }

    public func serverDescription() async -> String? {
        String(localized: "Local Demo · No NAS Required", bundle: .module, locale: AppLocalization.locale(for: .module))
    }
}
