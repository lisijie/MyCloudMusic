# 汐音 · Synology NAS 音乐播放器

一个用 SwiftUI 写的原生 iOS 音乐播放器，直接串流群晖 NAS 上的音乐。界面与交互参考网易云音乐，围绕「推荐、歌单、喜欢、歌手、播放器」组织。

**无需第三方音乐服务**：登录你自己的 DiskStation，歌曲、封面、歌词和歌单都从 Audio Station 直连获取，不经过任何中转服务器。

<p align="center">
  <img src="docs/screenshots/01-home.jpg" width="280" alt="首页" />
  <img src="docs/screenshots/05-player.jpg" width="280" alt="播放器" />
  <img src="docs/screenshots/09-favorites.jpg" width="280" alt="我喜欢" />
</p>

## 功能

- **推荐首页**：每日推荐（同一天内稳定）、推荐歌单、最近播放、热门歌手、专辑推荐、全部歌曲入口。
- **歌单**：同步 Audio Station 的普通/智能歌单，歌单详情展示歌曲，支持播放全部、随机播放、加入队列。
- **我喜欢**：本机收藏，支持搜索、播放全部、随机播放；喜欢状态与最近播放本地持久化。
- **歌手**：按拼音首字母分组，歌手详情展示热门歌曲、专辑与全部歌曲。
- **专辑**：封面、年份、曲目与整张播放。
- **搜索**：歌曲、歌手、专辑、歌单即时搜索，最近搜索历史。
- **播放**：
  - 底部迷你播放器 + 全屏播放器
  - 黑胶唱片播放界面：唱片持续旋转，暂停时停转，内嵌封面（来自 Audio Station 封面接口）显示在唱片中央
  - 封面 / LRC 歌词切换，歌词自动滚动与点击跳转
  - 进度拖动、随机播放、列表循环、单曲循环
  - 播放队列查看、跳播、移除、清空
  - AirPlay 路由、睡眠定时
- **系统集成**：后台播放、锁屏与控制中心播放信息（上一曲 / 播放暂停 / 下一曲）、远程控制、iOS 26 灵动岛封面。
- **NAS 连接**：DSM 账号登录（含两步验证）、Audio Station 版本自动发现、HTTPS / 自签名证书选项、共享与个人音乐库。
- **本地 SQLite 数据库**：喜欢、最近播放、曲库、歌单和歌单歌曲缓存统一存入 `music.sqlite3`；喜欢/最近按 live/demo 分开，升级时自动迁移旧 JSON 数据。
- **演示模式**：没有 NAS 也能完整体验。内置原创示例曲库，并用本地实时合成的音频真实播放。
- **深色模式**、iPhone 小屏适配、系统钥匙串保存密码。

## 本次更新

- **歌手识别修正**：优先读取 Audio Station 的 `additional.song_tag.artist`，不再被顶层摘要字段误导；缺少 track artist 时回退到 `album_artist`；大小写/空白差异会合并；完全没有艺人的歌曲归入「未知歌手」。连接 NAS 后重新同步即可生效（「我的 → 立即同步」）。
- **锁屏控制顺序**：只启用「上一曲 / 播放暂停 / 下一曲」和进度拖动，移除了会插进按钮中间的 ±15 秒跳过命令。
- **黑胶唱片播放器**：唱片以 20 秒一圈旋转，暂停时停在当前角度；歌曲封面（若有内嵌封面则显示内嵌图）位于唱片中央。

## 截图

| 首页 | 歌单 | 歌单详情 |
| --- | --- | --- |
| ![首页](docs/screenshots/01-home.jpg) | ![歌单](docs/screenshots/02-playlists.jpg) | ![歌单详情](docs/screenshots/03-playlist-detail.jpg) |
| **播放器** | **歌词** | **播放队列** |
| ![播放器](docs/screenshots/05-player.jpg) | ![歌词](docs/screenshots/06-lyrics.jpg) | ![播放队列](docs/screenshots/07-queue.jpg) |
| **我喜欢** | **歌手** | **歌手详情** |
| ![我喜欢](docs/screenshots/09-favorites.jpg) | ![歌手](docs/screenshots/10-artists.jpg) | ![歌手详情](docs/screenshots/11-artist-detail.jpg) |
| **搜索** | **我的** | **连接 NAS** |
| ![搜索](docs/screenshots/08-search.jpg) | ![我的](docs/screenshots/12-profile.jpg) | ![连接 NAS](docs/screenshots/13-login.jpg) |

欢迎页、迷你播放器、深色模式与更多截图见 [截图图集](docs/SCREENSHOTS.md)。

## 环境要求

- Xcode 16 及以上（本工程在 Xcode 27.2 / iOS 27.2 SDK 验证）
- iOS 17.0 及以上
- 群晖 DSM 6.2 / 7.x，且已安装 **Audio Station** 套件
- 手机与 NAS 处于同一局域网，或已通过 VPN / 反向代理连通

## 快速开始

### 打开工程

仓库内已经包含生成好的 `SynoMusic.xcodeproj`，可以直接打开：

```bash
open SynoMusic.xcodeproj
```

1. 在 Target → Signing & Capabilities 中选择你的开发团队。
2. 按需修改 `PRODUCT_BUNDLE_IDENTIFIER`（默认 `com.yunxi.music`）。
3. 选择模拟器或真机运行。

如果修改了 `project.yml`，可以用 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 重新生成：

```bash
brew install xcodegen
xcodegen generate
```

### 连接群晖

首次启动会显示欢迎页，点击「连接我的群晖」：

1. 填写 NAS 地址（例如 `192.168.1.10` 或 `nas.local`）与 DSM 端口（HTTP 默认 `5000`，HTTPS 默认 `5001`）。
2. 填写 DSM 账号密码。开启了两步验证的账号会要求输入 6 位动态验证码。
3. 如果使用群晖默认自签名 HTTPS 证书，展开「高级选项」并打开「允许自签名证书」。
4. 选择「共享」或「个人」音乐库（对应 Audio Station 的共享音乐 / 个人音乐）。
5. 点击连接，等待歌曲库同步完成。

也可以在地址栏直接粘贴 `http://192.168.1.10:5000`、`https://nas.example.com` 这样的完整地址，应用会自动拆出主机和端口。

### 演示模式

- 欢迎页点击「先听听演示」；或
- 在登录页点击「没有 NAS？先体验演示模式」；或
- 启动时附加参数 `-demo`。

演示模式会展示 15 首原创示例歌曲、4 个歌单和 LRC 歌词，播放的音频由应用在本地实时合成，不包含任何受版权保护的素材。

## 构建与测试

### 核心包单元测试

```bash
cd Packages/SynoMusicCore
swift test
```

当前 **46 个单元测试**全部通过，覆盖 API 解析、请求编码、播放队列、歌词、本地存储与演示音频。

### iOS App 构建（模拟器、免签名）

```bash
./Scripts/build_simulator.sh
# 或指定目标
DESTINATION='platform=iOS Simulator,name=iPhone 18 Pro' ./Scripts/build_simulator.sh
```

### UI 自动化测试

```bash
xcodebuild -project SynoMusic.xcodeproj -scheme SynoMusic \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  test
```

当前 **3 个 UI 测试**全部通过：完整浏览/搜索/播放/歌词/队列流程、喜欢页、首次启动欢迎与登录流程。

### 网络层端到端验证（无需真实 NAS）

仓库里带了一个只实现 Audio Station 所需接口的 mock 服务端：

```bash
python3 Scripts/mock_nas.py --port 18080
```

另开终端运行探针：

```bash
swift run --package-path Packages/SynoMusicCore SynoMusicProbe \
  http://127.0.0.1:18080 tester secret
```

预期最后一行是 `PROBE_OK`。它会验证登录、分页歌曲、歌单、歌单歌曲、歌词、封面、音频流和退出登录。详细结果见 [验证记录](docs/verification.md)。

## 架构

```
SynoMusic/                     iOS App（SwiftUI）
├── App/                       入口、RootView、@Observable AppModel、偏好
├── DesignSystem/              主题、封面、歌曲行、媒体卡片、通用组件
├── Features/
│   ├── Home/                  推荐首页
│   ├── Playlists/             歌单列表与详情
│   ├── Favorites/             我喜欢
│   ├── Artists/               歌手、歌手详情、专辑详情
│   ├── Search/                搜索
│   ├── Player/                迷你播放器、全屏播放器、歌词、队列
│   ├── Settings/              我的、NAS 登录、关于
│   └── Onboarding/            欢迎页
├── Services/                  NowPlaying / 锁屏、封面缓存
└── Resources/                 Asset Catalog、App Icon

Packages/SynoMusicCore/        本地 Swift Package（可独立测试）
├── Models/                    Song / Album / Artist / Playlist / 队列 / LRC
├── API/                       SynologyClient、Audio Station 服务与容错解析
├── Playback/                  PlayerEngine（AVPlayer + 音频会话）
├── Store/                     SQLite 音乐库数据库、钥匙串凭据
└── Support/                   演示内容、WAV 合成、格式化工具
```

- **UI**：SwiftUI + Observation（`@Observable` / `@Environment`）。
- **播放**：`AVPlayer` + `AVAudioSession(.playback)`，`MPNowPlayingInfoCenter` 与 `MPRemoteCommandCenter` 实现锁屏和控制中心。
- **网络**：async/await `URLSession`，通过 `SYNO.API.Info` 自动发现接口路径与最高版本，兼容 DSM 6/7 的版本差异。
- **持久化**：SQLite 数据库（Application Support/SynoMusic/music.sqlite3）保存曲库、歌单、歌单歌曲缓存、喜欢和最近播放；喜欢/最近按 `live` / `demo` 作用域隔离；密码存入系统钥匙串。
- **封面**：自定义 `CoverImageCache`（内存 + URLCache）；无封面时根据歌曲信息生成渐变封面。
- **歌词**：Audio Station `getlyrics` + 自写 LRC 解析器，支持多时间戳、offset 与纯文本歌词回退。

### 使用的 Audio Station 接口

| 接口 | 用途 |
| --- | --- |
| `SYNO.API.Info` | 发现 API 路径与版本 |
| `SYNO.API.Auth` | 登录 / 退出（含 OTP） |
| `SYNO.AudioStation.Song` | 分页歌曲列表 |
| `SYNO.AudioStation.Playlist` | 歌单列表 / 歌单歌曲 |
| `SYNO.AudioStation.Lyrics` | LRC 歌词 |
| `SYNO.AudioStation.Cover` | 歌曲封面 |
| `SYNO.AudioStation.Stream` | 原始音频流 |
| `SYNO.AudioStation.Info` | 服务端描述信息 |

## 群晖侧准备

1. 打开「套件中心」，安装并启动 **Audio Station**。
2. 在 Audio Station 中把音乐放入共享文件夹，或使用个人音乐库。
3. 打开「控制面板 → 用户与群组 → 用户 → 应用程序」，确认该账号有 **Audio Station** 权限。
4. 确认该账号对音乐共享文件夹有读取权限。
5. 建议局域网内使用 HTTP；外网请使用 VPN 或配置 HTTPS 反向代理，不要把 DSM 端口直接暴露在公网。

## 已知限制

- 本项目是**第三方非官方客户端**，与群晖科技（Synology）无关联。
- 只读同步：不支持在 App 内新建/编辑/删除 NAS 歌单。
- 「我喜欢」保存在本机，不会写回 Audio Station。
- 暂不支持离线下载与本地缓存播放。
- 暂不支持 QuickConnect 或带路径前缀的反向代理（例如 `https://example.com/music/`）。
- 音频格式取决于 iOS AVFoundation；DSF、APE 等格式可能无法直接播放，FLAC / ALAC / WAV / MP3 / AAC 可正常使用。
- 播放器中央封面来自 Audio Station 的 `getsongcover` 接口（通常优先返回内嵌封面，其次是文件夹封面）；如果 NAS 没有为歌曲提供封面，会改用根据歌曲信息生成的渐变封面。
- 「允许自签名证书」只让登录和接口请求通过；AVPlayer 与封面加载使用系统网络栈，自签名 HTTPS 下可能拒绝播放/封面。遇到这种情况请改用局域网 HTTP、VPN 或在设备上信任群晖证书。
- 为支持用户自定义的局域网 HTTP/HTTPS 地址，Info.plist 中开启了 ATS 任意加载。个人使用没有问题；若要上架 App Store，需要改为 HTTPS 并收紧 ATS 配置。
- 当前仓库使用的 Bundle ID 是示例值，上架或长期使用前请改成你自己的。

## 隐私与安全

- NAS 密码默认保存在系统钥匙串（可在登录页关闭「记住密码」）。
- 音乐、封面、歌词直接在你与 NAS 之间传输，不经过任何第三方服务器。
- 「允许自签名证书」会跳过该 NAS 主机的证书链验证，仅建议在可信局域网内对自家群晖开启。
- App 不含统计 SDK、广告或遥测。

## 目录

- `SynoMusic.xcodeproj`：可直接打开的 Xcode 工程
- `project.yml`：XcodeGen 工程描述（修改后用 `xcodegen generate` 重新生成）
- `Packages/SynoMusicCore`：核心逻辑 Swift Package
- `SynoMusicUITests`：XCUITest
- `Scripts/mock_nas.py`：Audio Station 协议 mock
- `docs/verification.md`：构建、测试、SQLite 与探针的实际结果
- `docs/SCREENSHOTS.md`：完整截图图集

## License

[MIT](LICENSE)

音乐版权归原作者所有。本应用只负责播放你合法拥有的音乐，不提供任何音乐内容。
