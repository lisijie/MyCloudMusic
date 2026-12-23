import Foundation

/// Fictional, original demo content so the whole app can be explored before a
/// NAS is connected. Audio is synthesized locally on first play.
public enum DemoContent {
    private struct Seed {
        let title: String
        let artist: String
        let album: String
        let duration: TimeInterval
        let genre: String
        let track: Int
        let year: Int
        let codec: String
        let bitrate: Int
    }

    private static let seeds: [Seed] = [
        Seed(title: "夜航", artist: "晚风电台", album: "夜航", duration: 78, genre: "电子", track: 1, year: 2024, codec: "flac", bitrate: 980),
        Seed(title: "海边的信号塔", artist: "晚风电台", album: "夜航", duration: 92, genre: "电子", track: 2, year: 2024, codec: "flac", bitrate: 980),
        Seed(title: "凌晨四点的街", artist: "晚风电台", album: "夜航", duration: 104, genre: "电子", track: 3, year: 2024, codec: "mp3", bitrate: 320),
        Seed(title: "雨后森林", artist: "林间雨", album: "雨后森林", duration: 85, genre: "民谣", track: 1, year: 2023, codec: "flac", bitrate: 1050),
        Seed(title: "苔藓与光", artist: "林间雨", album: "雨后森林", duration: 72, genre: "民谣", track: 2, year: 2023, codec: "flac", bitrate: 1050),
        Seed(title: "溪水向东", artist: "林间雨", album: "雨后森林", duration: 96, genre: "民谣", track: 3, year: 2023, codec: "mp3", bitrate: 320),
        Seed(title: "Midnight Drive", artist: "Neon Harbor", album: "Midnight Drive", duration: 113, genre: "Synthwave", track: 1, year: 2025, codec: "flac", bitrate: 920),
        Seed(title: "Chrome Hearts", artist: "Neon Harbor", album: "Midnight Drive", duration: 101, genre: "Synthwave", track: 2, year: 2025, codec: "mp3", bitrate: 320),
        Seed(title: "Afterglow", artist: "Neon Harbor", album: "Midnight Drive", duration: 87, genre: "Synthwave", track: 3, year: 2025, codec: "mp3", bitrate: 320),
        Seed(title: "纸飞机", artist: "纸飞机乐队", album: "纸飞机", duration: 82, genre: "摇滚", track: 1, year: 2022, codec: "flac", bitrate: 1010),
        Seed(title: "夏日终曲", artist: "纸飞机乐队", album: "纸飞机", duration: 99, genre: "摇滚", track: 2, year: 2022, codec: "mp3", bitrate: 320),
        Seed(title: "飞往北方", artist: "纸飞机乐队", album: "纸飞机", duration: 108, genre: "摇滚", track: 3, year: 2022, codec: "mp3", bitrate: 320),
        Seed(title: "山雾", artist: "Mori", album: "山雾", duration: 91, genre: "氛围", track: 1, year: 2024, codec: "flac", bitrate: 940),
        Seed(title: "松针落下的声音", artist: "Mori", album: "山雾", duration: 69, genre: "氛围", track: 2, year: 2024, codec: "flac", bitrate: 940),
        Seed(title: "无人知晓的湖", artist: "Mori", album: "山雾", duration: 115, genre: "氛围", track: 3, year: 2024, codec: "mp3", bitrate: 320)
    ]

    public static let songs: [Song] = seeds.enumerated().map { index, seed in
        Song(
            id: "demo-\(index + 1)",
            title: seed.title,
            artist: seed.artist,
            album: seed.album,
            albumArtist: seed.artist,
            duration: seed.duration,
            trackNumber: seed.track,
            discNumber: 1,
            year: seed.year,
            genre: seed.genre,
            fileExtension: seed.codec,
            bitrate: seed.bitrate,
            codec: seed.codec,
            rating: (index % 5 == 0) ? 5 : 0,
            coverID: "demo-cover-\(index + 1)",
            localAssetName: "demo-\(index + 1)"
        )
    }

    public static let playlists: [Playlist] = [
        Playlist(id: "demo-playlist-1", name: "深夜驾驶", songCount: 6, kind: .demo),
        Playlist(id: "demo-playlist-2", name: "专注时刻", songCount: 8, kind: .demo),
        Playlist(id: "demo-playlist-3", name: "雨天散步", songCount: 5, kind: .demo),
        Playlist(id: "demo-playlist-4", name: "清晨醒来", songCount: 4, kind: .demo)
    ]

    public static let playlistSongs: [String: [String]] = [
        "demo-playlist-1": ["demo-7", "demo-9", "demo-1", "demo-8", "demo-13", "demo-15"],
        "demo-playlist-2": ["demo-13", "demo-14", "demo-15", "demo-4", "demo-5", "demo-6", "demo-10", "demo-12"],
        "demo-playlist-3": ["demo-4", "demo-5", "demo-6", "demo-13", "demo-10"],
        "demo-playlist-4": ["demo-2", "demo-3", "demo-11", "demo-1"]
    ]

    public static let initialFavoriteIDs = ["demo-1", "demo-4", "demo-7", "demo-13"]
    public static let initialRecentIDs = ["demo-10", "demo-2", "demo-8", "demo-5", "demo-15", "demo-3"]

    /// Demo songs are spread over the last week so that "Recently added" and
    /// its relative timestamp look realistic on first launch.
    public static var library: MusicLibrary {
        let now = Date()
        let datedSongs = songs.enumerated().map { index, song in
            var copy = song
            let hoursAgo = 2 + (songs.count - 1 - index) * 12
            copy.addedAt = now.addingTimeInterval(-Double(hoursAgo) * 3600)
            return copy
        }
        return MusicLibrary(songs: datedSongs, playlists: playlists, syncedAt: now)
    }

    public static func song(id: String) -> Song? {
        songs.first { $0.id == id }
    }

    public static func songs(in playlist: Playlist) -> [Song] {
        (playlistSongs[playlist.id] ?? []).compactMap(song(id:))
    }

    public static func lyrics(for song: Song) -> Lyrics? {
        guard let raw = lyricsText[song.title] else { return nil }
        let lyrics = LRCParser.parse(raw)
        return lyrics.isEmpty ? nil : lyrics
    }

    private static let lyricsText: [String: String] = [
        "夜航": """
        [ti:夜航]
        [ar:晚风电台]
        [00:00.00]夜航
        [00:02.50]晚风电台
        [00:06.00]城市的灯沉入海面
        [00:12.50]我把心事交给晚风
        [00:19.00]沿着没有名字的航线
        [00:25.50]去追一颗不肯睡的星
        [00:32.00]如果明天还会到来
        [00:38.50]就让今夜长一点
        [00:45.00]在云层之上慢慢飞
        [00:51.50]把孤独调成静音
        [00:58.00]灯塔熄灭之前
        [01:04.50]请记得我的名字
        [01:11.00]夜航 夜航
        [01:17.50]向更深的蓝
        """,
        "雨后森林": """
        [ti:雨后森林]
        [ar:林间雨]
        [00:00.00]雨后森林
        [00:05.00]林间雨
        [00:09.00]叶子接住最后一滴雨
        [00:16.00]泥土把秘密说给树根
        [00:23.00]我踩着松软的苔藓
        [00:30.00]听见光落下来的声音
        [00:37.00]风穿过很远的地方
        [00:44.00]带来你捎来的回信
        [00:51.00]如果森林也会做梦
        [00:58.00]梦里一定有你的脚印
        [01:05.00]让我在这片绿里
        [01:12.00]再安静一会儿
        [01:19.00]等雾散去 等鸟鸣起
        """,
        "Midnight Drive": """
        [ti:Midnight Drive]
        [ar:Neon Harbor]
        [00:00.00]Midnight Drive
        [00:04.00]Neon Harbor
        [00:08.00]Headlights carve the empty road
        [00:15.00]City lights are fading slow
        [00:22.00]Radio plays a ghost of you
        [00:29.00]Chrome and rain and midnight blue
        [00:36.00]We were young, we were wired
        [00:43.00]Burning bright, never tired
        [00:50.00]Drive with me into the dawn
        [00:57.00]All the maps are almost gone
        [01:04.00]Midnight drive, midnight drive
        [01:11.00]Keep the engine, keep the sky
        [01:18.00]Every exit says your name
        [01:25.00]But I'm driving all the same
        """,
        "纸飞机": """
        [ti:纸飞机]
        [ar:纸飞机乐队]
        [00:00.00]纸飞机
        [00:04.00]纸飞机乐队
        [00:08.00]把没说出口的话
        [00:15.00]折成一只纸飞机
        [00:22.00]从教学楼的天台
        [00:29.00]飞向六月的风里
        [00:36.00]如果它能飞到
        [00:43.00]你住的街区
        [00:50.00]请替我说一句
        [00:57.00]明天还要一起
        [01:04.00]纸飞机 别落地
        [01:11.00]带我去见那个夏天
        [01:18.00]纸飞机 飞吧
        [01:25.00]穿过大雨和人群
        """,
        "山雾": """
        [ti:山雾]
        [ar:Mori]
        [00:00.00]山雾
        [00:06.00]Mori
        [00:12.00]松针落在旧石阶
        [00:21.00]雾从谷底慢慢爬上来
        [00:30.00]我没有带地图
        [00:39.00]只带了一点期待
        [00:48.00]看不见山顶
        [00:57.00]也听不见来路
        [01:06.00]就跟着雾走
        [01:15.00]走到云开的地方
        """,
        "海边的信号塔": """
        [ti:海边的信号塔]
        [ar:晚风电台]
        [00:00.00]海边的信号塔
        [00:08.00]晚风电台
        [00:16.00]塔顶的光转了一圈
        [00:26.00]还是没有你的船
        [00:36.00]海浪替我数着日子
        [00:46.00]一格 两格 三格
        [00:56.00]如果信号能穿过雨
        [01:06.00]请告诉你我还在
        """
    ]
}

public enum StableHash {
    public static func seed(_ string: String) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return hash
    }
}

public extension Song {
    var visualSeed: UInt64 { StableHash.seed(title + album + artist) }
}
