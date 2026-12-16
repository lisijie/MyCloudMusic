import CryptoKit
import Foundation

/// Stores one playback snapshot per server/account namespace.
public actor PlaybackStateStore {
    private let directory: URL

    public init(directory: URL? = nil) {
        self.directory = directory
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
                .appendingPathComponent("SynoMusic", isDirectory: true)
                .appendingPathComponent("PlaybackState", isDirectory: true)
            ?? FileManager.default.temporaryDirectory
                .appendingPathComponent("SynoMusicPlaybackState", isDirectory: true)
    }

    public func load(namespace: String) throws -> PlaybackSnapshot? {
        let url = fileURL(namespace: namespace)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(PlaybackSnapshot.self, from: Data(contentsOf: url))
    }

    public func save(_ snapshot: PlaybackSnapshot, namespace: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(snapshot)
        try data.write(to: fileURL(namespace: namespace), options: .atomic)
    }

    public func remove(namespace: String) throws {
        let url = fileURL(namespace: namespace)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    private func fileURL(namespace: String) -> URL {
        let digest = SHA256.hash(data: Data(namespace.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(name).appendingPathExtension("json")
    }
}
