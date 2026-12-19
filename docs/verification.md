# 验证记录

最近更新：2026-12-18（多语言适配）
环境：macOS 26.7.2（25G332）、Xcode 27.2（27B52）、Swift 6.2.1。本机未安装 iOS Simulator runtime。

> 2026-12-18 更新：多语言适配已重新编译，并运行核心单元测试和文案校验；第 4–9 节是此前功能验证记录，本轮未重新执行。

## 1. 核心逻辑单元测试

```bash
cd Packages/SynoMusicCore
# 需要 Xcode 提供的 XCTest；若 xcode-select 指向 CommandLineTools，请先切换 Xcode 工具链，
# 或在命令前设置 DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift test
```

结果：**133 tests, 0 failures**（Xcode 27.2 工具链）。

覆盖：Audio Station JSON 解析、请求编码、播放队列、音频缓存 LRU 与跨实例持久化、LRC 解析、在线歌词候选匹配、纯文本回退、乐器曲排除、歌词缓存跨实例持久化、SQLite 存储、QuickConnect ID 规范化与旧配置兼容解码，以及语言解析与回退、Locale 构造、日期与时长格式化、未知内容的本地化显示和稳定身份键。

LRCLIB 使用其公开的 `GET /api/get` 和 `GET /api/search` 接口。实际请求已验证返回 HTTP 200，包含布局所用的 `trackName`、`artistName`、`albumName`、`duration`、`plainLyrics`、`syncedLyrics` 和 `instrumental` 字段。

## 2. iOS App 构建

Debug 模拟器构建（带 key 提取）：

```bash
xcodebuild -project SynoMusic.xcodeproj -scheme SynoMusic \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  SWIFT_EMIT_LOC_STRINGS=YES build
```

结果：`BUILD SUCCEEDED`（Debug-iphonesimulator，iOS 17.0 deployment target，clean build）。

Release 真机构建（未签名）：

```bash
xcodebuild -project SynoMusic.xcodeproj -scheme SynoMusic \
  -destination 'generic/platform=iOS' -configuration Release \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

结果：`BUILD SUCCEEDED`（arm64-apple-ios17.0）。

构建产物 Info.plist 检查：

- `CFBundleDevelopmentRegion` = en
- `CFBundleDisplayName` = NanoMusic；简体中文 / 繁体中文的 `InfoPlist.strings` 分别为「纳米音乐」/「納米音樂」
- `CFBundleLocalizations` = en、zh-Hans、zh-Hant、ja、ko、es
- `CFBundleName` = SynoMusic（未翻译）
- `MinimumOSVersion` = 17.0
- `UIBackgroundModes` = audio
- `NSLocalNetworkUsageDescription` 已配置，且六种语言均有本地化值
- `UILaunchScreen` = LaunchBackground

## 3. UI 自动化测试

```bash
xcodebuild -project SynoMusic.xcodeproj -scheme SynoMusic \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -resultBundlePath TestResults.xcresult test
```

本环境未安装 iOS Simulator runtime，无法实际执行 UI 测试。已完成：

- `xcodebuild ... -destination 'generic/platform=iOS Simulator' build-for-testing` 成功（`TEST BUILD SUCCEEDED`）。
- `SynoMusicUITests` 当前包含 20 个测试方法；除语言矩阵用例外，测试固定以英语界面启动，断言已更新为当前界面文案。
- 新增 `testSupportedLanguagesAndEnglishFallback`：依次以 `en`、`zh-Hans`、`zh-Hant`、`ja`、`ko`、`es`、`fr` 启动，断言演示横幅和首页 tab 标签（`fr` 断言回退为英语）。
- 逐语种界面截图、换行和截断尚未进行目视检查，需要在安装 runtime 的环境中补做。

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
- 2026-12-18：按当前界面重新拍摄全部 15 张浅色 / 4 张深色截图（iPhone 18 Pro 与 iPhone 17e，iOS 27.3 模拟器），包含首页优化后的搜索按钮、私人漫游封面拼贴和迷你播放条布局。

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
- 已用 5 个单元测试覆盖默认值、跨实例读取、LRU 命中更新、即时降额清理和超大文件拒收；完整核心测试见第 1 节（本轮 133 项通过）。

## 10. 多语言适配（i18n）

实现要点：

- 源语言改为英文，新增 App、InfoPlist、Core 三个 String Catalog，覆盖 en、zh-Hans、zh-Hant、ja、ko、es。App Catalog 含 375 条 key，Core Catalog 含 70 条 key。
- 应用显示名中文为「纳米音乐」/「納米音樂」，其他语言为 NanoMusic；本地网络权限提示已本地化；`CFBundleName` 标记为不需要翻译。
- 界面文案、错误/状态/Toast、可访问性标签和系统权限提示均已本地化；内置演示曲库、NAS 音乐数据、用户输入的服务端消息保持原文。
- 日期和时长改用 Locale 感知的 Foundation 格式化；未知歌手/专辑/歌曲/歌单的显示兜底与稳定身份键分离，解析器不再把本地化占位符写入数据。
- 计数文案在英语和西班牙语中配置 `one`/`other` 复数变体；多参数译文使用位置参数。新增 `Scripts/check_localizations.py` 做完整性和占位符校验。

验证结果：

- 清理 DerivedData 后，Debug 模拟器构建和 Release 真机构建均成功。
- Core 单元测试：**133 tests, 0 failures**。
- 文案校验：`python3 Scripts/check_localizations.py --stringsdata-root build/DerivedData` 通过；检查 375 条 App key、70 条 Core key 和 InfoPlist 必需 key，没有编译器提取但未进入 Catalog 的 key；目标语言、占位符类型和参数、复数变体均通过。
- 构建产物检查：App 包含 en、es、ja、ko、zh-Hans、zh-Hant 六个 `.lproj`，每个语言都有 `InfoPlist.strings`；`en.lproj` 含 `Localizable.stringsdict`（复数变体）而非 `Localizable.strings`（其余英文文案走源 key），`es.lproj` 同时含 strings 和 stringsdict，ja/ko/zh-Hans/zh-Hant 含 `Localizable.strings`。嵌入式 `SynoMusicCore_SynoMusicCore.bundle` 含 zh-Hans、zh-Hant、ja、ko、es 五个 `.lproj`，英文回退到源 key。Release 产物结构一致。
- 补充验证了嵌套资源包机制：在带六个 `.lproj` 的 macOS App Bundle 中加载 Core 资源包，`-AppleLanguages (ja)` 时 `Bundle.preferredLocalizations` 为 ja，Core 的「Unknown Artist」「Lossless」等返回日文。
- 未完成项：UI 测试实际执行、六语种模拟器界面截图和布局检查（本机没有 iOS Simulator runtime）。UI 测试目标已通过 `build-for-testing` 编译。

## 11. 首页优化

- 首页头部仅保留搜索按钮，搜索右侧原来的「我的」快捷按钮已移除。
- 私人漫游卡片的封面拼贴按专辑 / 封面分组挑选最多 4 个不同封面；少于 4 个时剩余格子显示占位图，只有 1 个封面时才会重复填充。核心包新增 7 个 `ArtworkSelectionTests` 单元测试，`swift test` 共 140 项通过。
- 迷你播放条和 tab bar 一起参与 `RootView` 顶层 `VStack` 布局（不再以浮层盖在页面上），有播放条时页面可用高度自动让出播放条空间，滚动到底部时最后一行位于播放条上方。`testLastSongClearsBottomChromeWithMiniPlayer` 增加了 `lastSong.maxY <= miniPlayerPlay.minY` 断言；`testLastSongClearsBottomChromeWithMiniPlayer` 与 `testLastSongClearsBottomChromeWhenScrolledToBottom` 均在 iPhone 18 Pro（iOS 27.3）模拟器通过。
- 首页截图确认：搜索按钮右侧不再有按钮，拼贴的 4 张封面来自 4 个不同专辑（`夜航` / `雨后森林` / `Midnight Drive` / `纸飞机`）。
- 说明：`testDemoBrowsePlayAndManage` 在干净 HEAD（3be6187）上同样失败于 `songRow-demo-7` 匹配到多个元素，为既有问题，与本次改动无关。

## 12. 群晖歌单同步修复（真机）

- 真机：iPhone 15 Pro（iPhone16,1，iOS 26.7），已登录群晖账号 jesse（QuickConnect ID `jesseds218`）。
- 从设备的 `music.sqlite3` 看到本地歌单「谢霆锋精选」有 27 首歌，但 `local_playlist_sync` 为空；随后在设备上抓取到 `createPlaylist` 请求返回 `api(code: 105, "没有权限访问该内容…")`。
- 真机参数探测：`method=create` 带 `library=shared` 或使用 GET 都返回 105；不带 `library` 或带 `library=personal` 则创建成功并返回 `playlist_personal_normal/<id>`。原因是 `createPlaylist` 把用户的音乐库选项（shared/personal）误当成了歌单类型。
- 修复：创建个人歌单时固定传 `library=personal`（代码中有中文注释说明）。修复后在真机上同步成功：创建返回 id，`updatePlaylistSongs` 成功，`local_playlist_sync` 写入了远端 id 与 synced_at，再次同步不会重复创建。
- 说明：调试期间在 NAS 上创建过 `Probe-*`、`P2-*` 测试歌单并调用过删除接口；若 Audio Station 中仍能看到，请手动删除。
- 调试末尾 QuickConnect 的 `get_server_info` 返回 errno 4（「找不到该 QuickConnect ID」），暂时无法再次连接；排查代码已全部移除，仅保留上述参数修复。Core 单元测试 140 项通过，真机构建成功。

## 13. 远程歌单可编辑（Audio Station）

- 核心模型新增 `Playlist.isEditable`：本地歌单、普通 Audio Station 歌单可编辑；智能歌单、收藏、演示歌单保持只读。
- `AppModel` 的 `add` / `remove` / `renamePlaylist` / `deletePlaylist` 增加远端分支：先拉取最新的 `fetchPlaylistSongs`，再调用 `updatePlaylistSongs` / `replacePlaylist` / `deletePlaylist`；成功后同步更新 `library.playlists` 的计数、`playlistSongsCache` 和 SQLite 缓存，界面即时刷新。
- `PlaylistDetailView` 的「+ 添加歌曲」、重命名、删除菜单不再只对本地歌单显示；`SongRow` 的「添加到歌单」菜单和左滑「从歌单移除」也覆盖可编辑的 Audio Station 歌单；`PlaylistsView` 列表长按删除同样覆盖远程歌单。
- 本地化新增 2 条 App Catalog key（共 377 条），六种语言均已补齐，`check_localizations.py` 通过；新增 `Playlist.isEditable` 单元测试，Core 141 项通过；模拟器 Debug 构建成功。
- 顺带修复：`synchronizeLocalPlaylists` 捕获 `playlistWritePermissionDenied` 时也会写入 `syncError`，首页的同步横幅能看到失败原因（此前只有手动操作时的 toast）。
- 真机测试：当时 QuickConnect 的 `get_server_info` 返回 errno 4，无法连接；后续连上后的验证见第 14 节。

## 14. 歌单同步 / 远程歌单编辑失败的接口参数修正（真机）

真机连上后抓取日志发现，除了 `create` 的 `library` 之外，Audio Station Playlist 接口还有多处参数与真实服务端不一致：

- `fetchPlaylists`（list）：`library` 应为 `all`、`limit` 应为正数（100000）。原来的 `library=shared` + `limit=-1` 返回的是旧的 6 条歌单缓存（新建的歌单看不到、已删的歌单仍出现，所以「删除失败」）。
- `fetchPlaylistSongs`（getinfo）：必须传 `library=all`、`limit=100000`、`additional=songs,songs_song_tag,songs_song_audio`，歌曲在响应 `data.playlists[0].additional.songs` 里；原来的 additional 不包含 `songs` → 永远解析出 0 首，后续替换歌曲时 `currentCount=0` → `offset=-1` 被服务端以 411 拒绝。
- `updatesongs`（整表替换）：必须带 `library=personal`、`offset=0`、`limit=-1`。之前不带 `library` 时接口返回「成功」但什么也没改；带 `offset=-1` 则返回 411。
- `rename` 的参数名是 `new_name`（不是 `name`）。
- 同名歌单再次 `create` 会被拒（406）。所以同步时会先在远端查找同名且尚未绑定的普通歌单，找到就认领（bind）并把本地歌曲写回去，避免重复创建失败。
- 以上参数与开源实现 Trackhop 的 `SynologyProvider` 中写歌单的调用一致。

真机验证（iPhone 15 Pro，iOS 26.7）：
- 同步成功：`synchronizeLocalPlaylists` 返回 `playlist_personal_normal/14`，`fetchPlaylistSongs` 读回 **27 首**，`local_playlist_sync` 写入了远端 id + synced_at。
- 删除远端歌单成功：删除 `playlist_personal_normal/12`（`Probe-…`）后，列表只剩「谢霆锋精选」。
- 调试产生的 `Probe-*` / `P2-*` / `PSDup-*` / `PSProbe-*` 测试歌单已被清掉，NAS 上只余「谢霆锋精选」。
- Core 142 项测试通过（新增 getinfo `playlists[].additional.songs` 解析测试），模拟器与真机 Debug 构建成功。
