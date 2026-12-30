# 汐音 · Synology NAS 音乐播放器

一个用 SwiftUI 写的原生 iOS 音乐播放器，直接串流群晖 NAS 上的音乐。界面与交互参考网易云音乐，围绕「推荐、歌单、喜欢、歌手、播放器」组织。

**音乐直连 NAS**：登录你自己的 DiskStation，歌曲、封面、歌单和首选歌词都从 Audio Station 直连获取。Audio Station 缺词时，可选用 [LRCLIB](https://lrclib.net) 在线补全歌词，成功结果会缓存在本机。

<p align="center">
  <img src="docs/screenshots/01-home.jpg" width="280" alt="首页" />
  <img src="docs/screenshots/05-player.jpg" width="280" alt="播放器" />
  <img src="docs/screenshots/09-favorites.jpg" width="280" alt="我喜欢" />
</p>

## 功能

- **推荐首页**：快捷播放四宫格（每日推荐、喜欢的音乐、智能漫游、最近添加）、常听歌单、常听专辑、常听歌手三条横向精选；头部与底部导航保持原样，支持深色与浅色外观。
- **歌单**：顶部依次提供“所有专辑、最近播放、NAS 曲库、本地缓存”快捷入口，下方统一展示自建与 Audio Station 歌单；自建歌单支持创建、重命名、删除、加歌和移除。
- **我喜欢**：本机收藏，支持搜索、播放全部、随机播放；喜欢状态与最近播放本地持久化。
- **歌手**：按拼音首字母分组，歌手详情展示热门歌曲、专辑与全部歌曲。
- **专辑**：封面、年份、曲目与整张播放。
- **搜索**：歌曲、歌手、专辑、歌单即时搜索，最近搜索历史。
- **播放**：
  - 底部迷你播放器 + 全屏播放器
  - 黑胶唱片播放界面：唱片持续旋转，暂停时停转，内嵌封面（来自 Audio Station 封面接口）显示在唱片中央
  - 封面 / LRC 歌词切换，歌词自动滚动与点击跳转；Audio Station 缺词时可从 LRCLIB 补全并持久化缓存
  - 进度拖动、随机播放、列表循环、单曲循环
  - 播放队列查看、跳播、移除、清空
  - AirPlay 路由、睡眠定时
- **个性化播放**：
  - 每日推荐：按近期喜欢、久未播放、未播放和最近添加的歌曲混合生成，每天保持稳定
  - 智能漫游：避开最近播放的歌曲，降低连续同一歌手的概率
  - 常听歌单、专辑和歌手按播放次数与最近播放时间加权排序
- **播放记录**：
  - 记录每次播放的开始时间、实际收听时长、来源、跳过状态和循环状态
  - 使用累计统计表支持首页高频查询，使用明细表支持听歌报告
- **个人听歌档案**：
  - 支持近 7 天、近 30 天、今年和全部时间
  - 展示听歌时长、播放次数、曲库探索率、歌曲 / 歌手 / 专辑 Top 10
  - 最近 35 天听歌日历与按日期查看播放足迹
- **系统快捷入口**：
  - Siri / 快捷指令支持每日推荐、喜欢的音乐、智能漫游和指定歌单
  - NanoMusic 桌面小组件提供每日推荐、喜欢的音乐和智能漫游入口
- **系统集成**：后台播放、锁屏与控制中心播放信息（上一曲 / 播放暂停 / 下一曲）、远程控制、iOS 26 灵动岛封面。
- **NAS 连接**：支持 QuickConnect ID 自动直连 / 中继、DSM 账号登录（含两步验证）、Audio Station 版本自动发现、HTTPS / 自签名证书选项、共享与个人音乐库。
- **本地歌曲缓存**：喜欢的 NAS 歌曲优先在后台缓存，播放其他 NAS 歌曲时也会缓存音频。默认上限 500 MB，可在「我的 → 本地歌曲缓存」调整为 200 MB 至 5 GB 或手动清除。
- **本地 SQLite 数据库**：喜欢、最近播放、曲库、歌单和歌单歌曲缓存统一存入 `music.sqlite3`；喜欢/最近按 live/demo 分开，升级时自动迁移旧 JSON 数据。
- **演示模式**：没有 NAS 也能完整体验。内置原创示例曲库，并用本地实时合成的音频真实播放。
- **深色模式**、iPhone 小屏适配、系统钥匙串保存密码。
- **多语言**：自动跟随系统语言，支持英语、简体中文、繁体中文、日语、韩语和西班牙语；系统没有匹配语言时回退英语。

## 本次更新

- **统一播放指令**：App、Siri 和桌面小组件通过 nanomusic://play 进入同一套播放命令，播放来源和听歌统计保持一致。
- **Siri 快捷指令**：支持播放每日推荐、喜欢的音乐、智能漫游，也可以在快捷指令编辑器中传入歌单名称。
- **NanoMusic 桌面小组件**：新增小号和中号组件，提供 Daily、Liked、Roam 三个快捷播放入口。
- **个人听歌档案**：新增听歌时长、播放次数、曲库探索率、分时段排行榜、35 天听歌日历和按日播放足迹。
- **逐次播放记录**：新增播放明细与累计统计双表设计，暂停、切歌、后台保存时增量写入，避免每秒写数据库。
- **常听排序**：专辑、歌单和歌手使用播放次数与时间衰减计算得分，每 30 天半衰。
- **每日推荐与智能漫游**：每日推荐按不同偏好来源混合选曲，智能漫游会避开最近播放并减少连续同一歌手。

- **首页按新设计稿重做**：头部与底部导航保持不变，主体改为「快捷播放」四宫格 + 常听歌单 / 常听专辑 / 常听歌手三条横向内容流；首页沿用应用原有的中性背景与卡片配色，并补齐浅色模式。
- **快捷播放卡片**：采用更简洁的中性圆角卡片，保留原有卡片底色，仅用轻微的类别色晕染区分四项操作；左侧是封面或彩色图标块，图标块右下角统一叠加白色播放角标，右侧是标题与说明，不再叠加装饰插画。
- **字号与其他页面一致**：分区标题 20 pt bold、快捷卡片 15 / 11.5 pt、内容卡片 14 / 11 pt，与歌单、歌手等页面保持同一字号层级。
- **快捷播放数据**：继续播放入口会恢复上次队列，并显示「上次播放：… · 歌手」；最近添加入口显示相对更新时间与歌曲数，点击播放最近添加的歌曲。
- **最近添加更真实**：演示模式歌曲补充了过去一周的添加时间，首次启动即可看到「更新于 2 小时前」。
- **入口精简**：「快捷播放」右上角不再显示「更多」；「最近添加」卡片标题改为「最近添加」，副标题仍显示更新时间与歌曲数。三条内容流的「查看全部」分别进入歌单、全部专辑与歌手页。
- **常听专辑**：专辑卡片不再显示任何音质标识。
- **页面精简**：移除「我的」页面右上角的信息图标和「所有专辑」页右上角的装饰图标；专辑详情页右上角的创建歌单按钮不再使用红色强调色。

### 此前更新

- **远程歌单可编辑**：Audio Station 的普通歌单现在也能像本地歌单一样添加/移除歌曲、重命名、删除；歌曲行的「添加到歌单」和左滑「从歌单移除」也已覆盖远程歌单（智能歌单仍只读）。
- **群晖歌单接口修正**：对齐 Audio Station 歌单的 list / getinfo / updatesongs / rename 参数，修复本地歌单无法同步到群晖、远程歌单歌曲读取为 0、重命名与删除失败的问题。
- **群晖歌单同步修复**：创建个人歌单时改用 Audio Station 的 `library=personal`，修复创建请求被 105 无权限拒绝、本地歌单无法同步到群晖的问题。
- **首页右上角**：移除搜索按钮右侧的「我的」快捷入口，只保留搜索。
- **私人漫游封面拼贴**：4 张缩略图优先使用不同专辑的封面，不再重复；只有一张封面可用时才重复填充。
- **迷你播放条避让**：有迷你播放条时会把播放条高度计入页面布局，页面底部内容不会被挡住。
- **音频缓存与 LRU**：播放已缓存的 NAS 歌曲时直接读取本地文件。超额或降低限额时按最近播放时间清理，尚未播放的歌曲最先淘汰。设置页可查看占用、调整容量及清空缓存。
- **QuickConnect**：登录页可直接填写 QuickConnect ID。应用会向群晖官方服务发现局域网、公网和中继地址，验证目标 NAS 后自动选择可用线路，不再要求手机与 NAS 处于同一网络。
- **歌手识别修正**：优先读取 Audio Station 的 `additional.song_tag.artist`，不再被顶层摘要字段误导；缺少 track artist 时回退到 `album_artist`；大小写/空白差异会合并；完全没有艺人的歌曲归入「未知歌手」。连接 NAS 后重新同步即可生效（「我的 → 立即同步」）。
- **锁屏控制顺序**：只启用「上一曲 / 播放暂停 / 下一曲」和进度拖动，移除了会插进按钮中间的 ±15 秒跳过命令。
- **黑胶唱片播放器**：唱片以 20 秒一圈旋转，暂停时停在当前角度；歌曲封面（若有内嵌封面则显示内嵌图）位于唱片中央。

## 多语言

界面自动跟随 iOS 系统语言，支持 English、简体中文、繁體中文、日本語、한국어、Español；系统偏好语言都不在支持列表时回退英语。App 内没有独立语言开关，可在系统「设置 → App → 语言」中单独调整，切换后 iOS 会重新载入界面。

应用显示名在中文环境为「纳米音乐」，其他语言为 NanoMusic。内置示例曲库、NAS 音乐数据、用户输入的歌单名和服务端返回的错误消息保持原文；界面文案、错误提示、权限提示、日期/时长格式和可访问性标签按语言本地化。实现方式、术语表和新增翻译的流程见 [多语言说明](docs/localization.md)。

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

系统集成的命令、快捷指令和小组件说明见 [系统集成](docs/integrations.md)。

## 环境要求

- Xcode 16 及以上（本工程在 Xcode 27.2 / iOS 27.2 SDK 验证）
- iOS 17.0 及以上
- 群晖 DSM 6.2 / 7.x，且已安装 **Audio Station** 套件
- 手机与 NAS 处于同一局域网，或已通过 QuickConnect / VPN / 反向代理连通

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

1. 选择 **QuickConnect** 并填写 QuickConnect ID（例如 `my-nas`），或切换到 **服务器地址** 填写 NAS 地址（例如 `192.168.1.10` 或 `nas.local`）与 DSM 端口（HTTP 默认 `5000`，HTTPS 默认 `5001`）。
2. 填写 DSM 账号密码。开启了两步验证的账号会要求输入 6 位动态验证码。
3. 如果使用群晖默认自签名 HTTPS 证书，展开「高级选项」并打开「允许自签名证书」。
4. 选择「共享」或「个人」音乐库（对应 Audio Station 的共享音乐 / 个人音乐）。
5. 点击连接，等待歌曲库同步完成。

QuickConnect 输入框也接受 `https://my-nas.quickconnect.cn/`、`https://my-nas.quickconnect.to/` 这类完整地址。国内环境优先查询 `global.quickconnect.cn`，国际环境优先查询 `global.quickconnect.to`，另一端点会作为兜底。服务器地址输入框可直接粘贴 `http://192.168.1.10:5000`、`https://nas.example.com` 等完整地址，应用会自动拆出主机和端口。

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

需要 Xcode 提供的 XCTest；如果 `xcode-select` 当前指向 CommandLineTools，请先切换到 Xcode，或在命令前设置 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`。

当前 **151 个单元测试**全部通过，覆盖 API 解析、请求编码、播放队列、音频缓存 LRU、LRC/在线歌词匹配与持久化缓存、本地歌单、QuickConnect、演示音频、逐次播放记录、每日推荐、智能漫游、听歌档案和最近播放时间，以及语言解析与回退、日期/时长格式化和未知内容的本地化显示。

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

UI 测试覆盖完整浏览/搜索/播放/歌词/队列流程、自建歌单加歌、喜欢页、首次启动欢迎与登录流程，以及六种语言与英语回退的冒烟检查（`testSupportedLanguagesAndEnglishFallback`）。除语言矩阵用例外，测试固定使用英文界面以保证断言稳定；运行前需要安装对应的 iOS Simulator runtime。

### 多语言文案校验

```bash
python3 Scripts/check_localizations.py
# 若刚完成带 SWIFT_EMIT_LOC_STRINGS=YES 的构建，同时核对编译器提取出的 key：
python3 Scripts/check_localizations.py --stringsdata-root build/DerivedData
```

脚本会检查三个 String Catalog 的目标语言覆盖、占位符类型与参数、复数变体，以及源 key 是否残留中文。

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
└── Resources/                 Asset Catalog、App Icon、String Catalogs

SynoMusicWidget/               WidgetKit 桌面小组件

Packages/SynoMusicCore/        本地 Swift Package（可独立测试）
├── Models/                    Song / Album / Artist / Playlist / 队列 / LRC
├── API/                       SynologyClient、Audio Station 服务与容错解析
├── Playback/                  PlayerEngine（AVPlayer + 音频会话）、AudioCache（LRU 音频缓存）
├── Store/                     SQLite 音乐库数据库、钥匙串凭据
└── Support/                   演示内容、WAV 合成、格式化工具、语言与 Locale 解析
```

- **UI**：SwiftUI + Observation（`@Observable` / `@Environment`）。
- **播放**：`AVPlayer` + `AVAudioSession(.playback)`，`MPNowPlayingInfoCenter` 与 `MPRemoteCommandCenter` 实现锁屏和控制中心。
- **网络**：async/await `URLSession`，通过 `SYNO.API.Info` 自动发现接口路径与最高版本，兼容 DSM 6/7 的版本差异。
- **持久化**：SQLite 数据库（Application Support/SynoMusic/music.sqlite3）保存曲库、歌单、歌单歌曲缓存、喜欢和最近播放；喜欢/最近按 `live` / `demo` 作用域隔离；密码存入系统钥匙串。
- **音频缓存**：`Library/Caches/SynoMusic/AudioCache` 保存已解析的远端音频和歌曲元数据。播放时更新 LRU 访问时间，总量不超过设置值。缓存目录不参与 iCloud 备份，系统也可在空间紧张时回收。
- **封面**：自定义 `CoverImageCache`（内存 + URLCache）；无封面时根据歌曲信息生成渐变封面。
- **多语言**：String Catalog 的源语言是英语，六种语言由系统自动选择；Core 资源包也有独立 Catalog，界面语言改变时日期、数字和错误信息使用同一 Locale。详见 [多语言说明](docs/localization.md)。
- **听歌数据**：recent_plays 保存每首歌的累计播放统计，play_events 保存逐次播放明细；首页读取统计表，听歌档案按时间范围读取明细表。
- **系统入口**：App Intents、Siri 快捷指令和 WidgetKit 小组件统一调用 nanomusic://play URL，由 AppModel 解析命令并建立播放队列。
- **歌词**：Audio Station `getlyrics` 优先；缺词时可选查询 LRCLIB，按标题、歌手、专辑与时长匹配，偏好同步 LRC，并缓存到 `Application Support/SynoMusic/online-lyrics-cache.json`。解析器支持多时间戳、offset 与纯文本歌词。

### 群晖接口

DSM 登录、曲库、歌单、媒体和 QuickConnect 的请求参数与返回字段见 [群晖接口文档](docs/synology-api.md)。

## 群晖侧准备

1. 打开「套件中心」，安装并启动 **Audio Station**。
2. 在 Audio Station 中把音乐放入共享文件夹，或使用个人音乐库。
3. 打开「控制面板 → 用户与群组 → 用户 → 应用程序」，确认该账号有 **Audio Station** 权限。
4. 确认该账号对音乐共享文件夹有读取权限。
5. 如需外网免 VPN 使用，打开「控制面板 → 外部访问 → QuickConnect」并记下 QuickConnect ID。
6. 建议局域网内使用 HTTP；外网优先使用 QuickConnect、VPN 或 HTTPS 反向代理，不要把 DSM 端口直接暴露在公网。

## 已知限制

- 本项目是**第三方非官方客户端**，与群晖科技（Synology）无关联。
- 自建歌单始终保存在本机，账号有歌单写入权限时同步到群晖（包括重命名、增删歌曲和删除歌单），权限不足时仅保存在本机；离线修改或同步失败会在下次连接/刷新时重试。专辑详情页支持按曲目顺序创建歌单。演示模式歌单仅存本机；群晖原有歌单仍只读。
- 「我喜欢」保存在本机，不会写回 Audio Station。
- 缓存会在歌曲开始播放且远端音频下载成功后生成；尚未提供单曲手动下载入口，离线时只能播放此前已缓存的歌曲。
- 暂不支持带路径前缀的反向代理（例如 `https://example.com/music/`）。
- FLAC / ALAC / WAV / MP3 / AAC 由 AVFoundation 直接播放；APE、DSF、WMA 等 iOS 不能直解的格式会自动请求 Audio Station 转成 320 kbps MP3 后再播放。CUE 分轨需要先由 Audio Station 成功索引，应用会按服务端返回的每首曲目 ID 独立播放。
- 播放器中央封面来自 Audio Station 的 `getsongcover` 接口（通常优先返回内嵌封面，其次是文件夹封面）；如果 NAS 没有为歌曲提供封面，会改用根据歌曲信息生成的渐变封面。
- 「允许自签名证书」只让登录和接口请求通过；AVPlayer 与封面加载使用系统网络栈，自签名 HTTPS 下可能拒绝播放/封面。遇到这种情况请改用局域网 HTTP、VPN 或在设备上信任群晖证书。
- 为支持用户自定义的局域网 HTTP/HTTPS 地址，Info.plist 中开启了 ATS 任意加载。个人使用没有问题；若要上架 App Store，需要改为 HTTPS 并收紧 ATS 配置。
- 当前仓库使用的 Bundle ID 是示例值，上架或长期使用前请改成你自己的。

## 隐私与安全

- NAS 密码默认保存在系统钥匙串（可在登录页关闭「记住密码」）。
- 使用服务器地址时，音乐、封面和首选歌词直接在你与 NAS 之间传输。使用 QuickConnect 时，地址发现会访问群晖 QuickConnect 服务；直连不可用时，连接会经过群晖中继。
- 「在线补全歌词」默认开启。只有 Audio Station 成功响应但缺词时，才会向 LRCLIB 发送歌曲标题、歌手、专辑和时长；歌词成功下载后会保存在本机，可在「我的 → 播放与外观」关闭该功能。
- 所喜欢或播放的 NAS 歌曲可按缓存设置保存在 App 的本地缓存目录，可在「我的 → 本地歌曲缓存」调整上限或清除。
- 「允许自签名证书」会跳过该 NAS 主机的证书链验证，仅建议在可信局域网内对自家群晖开启。
- App 不含统计 SDK、广告或遥测。

## 目录

- `SynoMusic.xcodeproj`：可直接打开的 Xcode 工程
- `project.yml`：XcodeGen 工程描述（修改后用 `xcodegen generate` 重新生成）
- `Packages/SynoMusicCore`：核心逻辑 Swift Package
- `SynoMusicUITests`：XCUITest
- `Scripts/mock_nas.py`：Audio Station 协议 mock
- `Scripts/check_localizations.py`：String Catalog 与提取 key 的校验脚本
- `docs/localization.md`：多语言实现、术语与新增翻译说明
- `docs/verification.md`：构建、测试、SQLite 与探针的实际结果
- `docs/SCREENSHOTS.md`：完整截图图集

## License

[MIT](LICENSE)

音乐版权归原作者所有。本应用只负责播放你合法拥有的音乐，不提供任何音乐内容。
