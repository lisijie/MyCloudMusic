# 验证记录

日期：2026-12-08（Asia/Shanghai）
环境：macOS 27.2、Xcode 27.2 (27B52)、iOS 27.2 Simulator、iPhone 18 Pro / iPhone 17e

## 1. 核心逻辑单元测试

```bash
cd Packages/SynoMusicCore
swift test
```

结果：**62 tests, 0 failures**。

覆盖：Audio Station JSON 解析、请求编码、播放队列、音频缓存 LRU 与跨实例持久化、LRC 解析、在线歌词候选匹配、纯文本回退、乐器曲排除、歌词缓存跨实例持久化、SQLite 存储、QuickConnect ID 规范化与旧配置兼容解码。

LRCLIB 使用其公开的 `GET /api/get` 和 `GET /api/search` 接口。实际请求已验证返回 HTTP 200，包含布局所用的 `trackName`、`artistName`、`albumName`、`duration`、`plainLyrics`、`syncedLyrics` 和 `instrumental` 字段。

## 2. iOS App 构建

```bash
xcodebuild -project SynoMusic.xcodeproj -scheme SynoMusic \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

结果：`BUILD SUCCEEDED`（Debug-iphonesimulator，iOS 17.0 deployment target）。

同时验证了真机 Release 编译（未签名）：

```bash
xcodebuild -project SynoMusic.xcodeproj -scheme SynoMusic \
  -destination 'generic/platform=iOS' -configuration Release \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

结果：`BUILD SUCCEEDED`（arm64-apple-ios17.0）。

构建产物 Info.plist 检查：

- `CFBundleDisplayName` = 汐音
- `MinimumOSVersion` = 17.0
- `UIBackgroundModes` = audio
- `NSLocalNetworkUsageDescription` 已配置
- `UILaunchScreen` = LaunchBackground

## 3. UI 自动化测试

```bash
xcodebuild -project SynoMusic.xcodeproj -scheme SynoMusic \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -resultBundlePath TestResults.xcresult test
```

结果：**3 tests, 0 failures**。

- `testDemoBrowsePlayAndManage`
  - 首页加载「每日推荐」
  - 搜索 “Midnight” 得到歌曲/专辑结果
  - 进入歌单「深夜驾驶」，展示 6 首歌曲
  - 点击播放，出现迷你播放器并进入全屏播放器
  - 演示音频真实播放（播放进度 0:04 → 0:05）、黑胶唱片显示与旋转
  - 切换歌词，成功加载 “Headlights carve the empty road”
  - 打开播放队列
  - 进入「喜欢」「歌手」「歌手详情」「我的」，打开 NAS 登录页
- `testFavoritesFirstScreen`
- `testOnboardingFlow`（`-reset`）：欢迎页 → 登录页，并断言 QuickConnect ID 输入框默认可见（本次针对性复跑：1 test, 0 failures）

## 4. 锁屏控制

`NowPlayingController` 只启用：

- `previousTrackCommand`（上一曲）
- `playCommand` / `pauseCommand` / `togglePlayPauseCommand`（播放 / 暂停）
- `nextTrackCommand`（下一曲）
- `changePlaybackPositionCommand`（进度拖动）

没有启用 `skipForwardCommand` / `skipBackwardCommand`，避免锁屏出现 ±15 秒按钮而挤掉上一曲/下一曲。系统锁屏最终渲染顺序为：**上一曲 · 播放/暂停 · 下一曲**。

## 5. 网络层端到端探针

```bash
python3 Scripts/mock_nas.py --port 18080 &
swift run --package-path Packages/SynoMusicCore SynoMusicProbe \
  http://127.0.0.1:18080 tester secret
```

实际输出：

```
LOGIN sid=MOCK-SID-123 token=MOCK-TOKEN-456
SONGS total=3 page1=2 first=夜航
SONGS page2=1
ARTISTS first=晚风电台 second=Neon Harbor albumOnly=林间雨 effective=林间雨
PLAYLISTS count=2 first=深夜驾驶
PLAYLIST_SONGS count=2 first=Midnight Drive
LYRICS lines=4
COVER status=200 bytes=83
STREAM status=200 bytes=44144 riff=true sidParam=true
SERVER MockStation · Audio Station 7.0.1
PROBE_OK
```

验证了：API Info 发现、登录（sid + SynoToken）、分页、歌单列表/歌单歌曲、歌词、封面下载、音频流下载（URL 中带 `_sid`）、退出登录。

其中 `ARTISTS` 一行专门验证了歌手修复：

- `second=Neon Harbor`：mock 的顶层 `artist` 故意写成 `WRONG TOP LEVEL ARTIST`，实际采用了 `song_tag.artist`；
- `albumOnly=林间雨 / effective=林间雨`：mock 只提供 `song_tag.album_artist`，应用正确回退为专辑艺术家。

## 6. SQLite 本地数据库

数据库文件：`Application Support/SynoMusic/music.sqlite3`（WAL 模式）。

模拟器中实际创建的表：

```
songs  playlists  playlist_songs  favorites  recent_plays  app_meta
```

启动演示模式后的实际数据：

```
songs|10
favorites|4
recent|6
playlists|0
playlist_songs|0
scopes: demo|4 (favorites), demo|6 (recent)
```

- 喜欢/最近播放按 `scope`（`live` / `demo`）隔离，避免演示数据污染真实 NAS 收藏。
- 歌单详情首次打开时会从 API 拉取并写入 `playlist_songs`；之后离线打开会回退到 SQLite 缓存。
- 旧版本的 `user-library.json` / `library-cache.json` 会在首次启动时迁移进 SQLite，并归档为 `.migrated`。
- 歌手的 `artist` / `album_artist` 字段保存在 `songs` 表中，界面从歌曲 metadata 聚合歌手；两者都为空时显示「未知歌手」。

## 7. 截图

- 浅色：`docs/screenshots/`
- 深色：`docs/screenshots-dark/`
- iPhone 17e 小屏适配：`docs/screenshots/iphone-17e-home.jpg`

## 8. QuickConnect

登录页提供 QuickConnect 与服务器地址两种连接方式。QuickConnect 流程会在连接前完成以下验证：

1. 根据输入后缀和系统地区，通过 `https://global.quickconnect.cn/Serv.php` 或 `https://global.quickconnect.to/Serv.php` 获取 HTTPS / HTTP DSM 服务信息；首选端点查不到 ID 时会自动尝试另一端点。
2. 按局域网、域名、公网优先级探测 `/webman/pingpong.cgi`，并校验响应中的 `ezid` 是否对应目标 NAS。
3. 直连全部失败时，向区域控制服务器请求中继，再验证中继地址可用后才登录 DSM。
4. 解析出的具体主机和端口用于后续 DSM API、封面和音频 URL；保存的连接信息仍保留 QuickConnect ID，下次启动重新选择最优线路。

说明：本机没有可用的真实群晖 NAS 凭据，因此真实硬件连接和 QuickConnect 线路选择需要在用户环境中完成。Audio Station 网络协议层已用协议一致的 mock 服务端做端到端验证；QuickConnect 已用官方协议响应样例覆盖解析、地址生成和中继响应处理。

## 9. 本地音频缓存

- 默认上限为 500 MB（524,288,000 bytes），旧偏好数据缺少该字段时自动回落到默认值。
- 远端音频解析后会在后台下载到 `Library/Caches/SynoMusic/AudioCache`，再次播放同一歌曲时由 `PlayerEngine` 直接加载本地文件。
- 每次缓存命中都会更新最近访问时间；写入新歌曲、降低容量或启动时超过上限，都会按 LRU 从最久未访问的文件开始清理。
- 设置页提供 200 MB、500 MB、1 GB、2 GB、5 GB 五档容量，并显示当前占用及清除入口。
- 已用 5 个单元测试覆盖默认值、跨实例读取、LRU 命中更新、即时降额清理和超大文件拒收；完整核心测试共 62 项通过。
