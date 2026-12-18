import Foundation

extension Song {
    /// 将通常会解析到同一张封面的歌曲归为一组。Audio Station 中同一专辑的歌曲
    /// 通常共用专辑封面，因此每个专辑只选一首歌即可避免重复显示同一张封面。
    /// 没有专辑信息的歌曲回退到其显式的封面 ID。
    public var artworkGroupKey: String {
        let albumName = album.trimmingCharacters(in: .whitespacesAndNewlines)
        if !albumName.isEmpty {
            let owner = (albumArtist.isEmpty ? effectiveArtist : albumArtist)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            return "album\u{1F}\(albumName.lowercased())\u{1F}\(owner)"
        }
        let cover = (coverID ?? id).trimmingCharacters(in: .whitespacesAndNewlines)
        return "cover\u{1F}\(cover)"
    }
}

extension Array where Element == Song {
    /// 从不同封面组中挑选最多 `limit` 首歌曲。
    /// 曲库只有一张可用封面时，会重复该封面以填满拼贴；否则不会复用封面。
    public func distinctArtworkSongs(limit: Int = 4) -> [Song] {
        guard limit > 0 else { return [] }
        var seen = Set<String>()
        var picks: [Song] = []
        for song in self where seen.insert(song.artworkGroupKey).inserted {
            picks.append(song)
            if picks.count == limit { break }
        }
        guard picks.count == 1, let only = picks.first else { return picks }
        return Array(repeating: only, count: limit)
    }
}
