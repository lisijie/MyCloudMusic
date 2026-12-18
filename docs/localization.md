# 多语言（i18n）说明

应用当前支持以下语言。英文是源语言，也是系统语言都不受支持时的回退语言。

| 语言 | 本地化代码 | 应用显示名 |
| --- | --- | --- |
| English | `en` | NanoMusic |
| 简体中文 | `zh-Hans` | 纳米音乐 |
| 繁體中文 | `zh-Hant` | 納米音樂 |
| 日本語 | `ja` | NanoMusic |
| 한국어 | `ko` | NanoMusic |
| Español | `es` | NanoMusic |

## 行为约定

- 语言完全由 iOS 按用户的系统语言和「设置 → App → 语言」中的单 App 语言选择，应用内没有单独的语言选择器。切换语言后 iOS 会重启 App。
- 六种语言都不在用户的偏好语言中时，回退到英文。`project.yml` 的 `developmentLanguage`、`Info.plist` 的 `CFBundleDevelopmentRegion` 都是 `en`，`CFBundleLocalizations` 显式列出六种语言。
- `zh-Hant` 覆盖台湾、香港、澳门的繁体中文；`zh-Hans` 覆盖简体中文；所有西班牙语地区共用 `es`。目前没有为单个地区再拆分翻译。
- 应用显示名和本地网络权限提示由 `InfoPlist.xcstrings` 本地化。`CFBundleName` 不是应用显示名，已标记为 `shouldTranslate: false`，保持基础值。
- App 内出现的品牌名与显示名保持一致：简体/繁体中文为「纳米音乐」/「納米音樂」，其他语言界面为 `NanoMusic`。

以下内容属于数据而不是界面文案，保持原样：

- 内置演示曲库的歌曲名、歌手、专辑、演示歌单名和歌词（作为音乐内容与 NAS 曲库保持一致）。
- 从 NAS 读取的歌曲、歌手、专辑、歌单、歌词等音乐数据。
- 服务端返回的错误 `message`、用户输入的搜索词和自建歌单名。
- 开发者日志、`SynoMusicProbe` 输出、测试数据和代码注释。

## 文件与实现结构

- `SynoMusic/Resources/Localizable.xcstrings`：App 界面文案。
- `SynoMusic/Resources/InfoPlist.xcstrings`：`CFBundleDisplayName`、`NSLocalNetworkUsageDescription`。`CFBundleName` 被显式排除翻译。
- `Packages/SynoMusicCore/Sources/SynoMusicCore/Resources/Localizable.xcstrings`：Core 包中会展示给用户的错误、状态和显示兜底文案。`Package.swift` 声明 `defaultLocalization: "en"` 并把 `Resources` 作为资源处理。
- Core 的 `Support/AppLanguage.swift` 负责：
  - 根据 `Bundle.preferredLocalizations` 解析支持的 `AppLanguage`，无法匹配时返回 `.english`。
  - 构造保留用户地区设置的 `Locale`，供日期和数字格式化使用；App 在根部注入 `.environment(\.locale, …)`。
- 文案查找：
  - SwiftUI 视图中的字面量（`Text`、`Button`、`Label`、`alert`、`navigationTitle`、可访问性标签、占位符等）直接使用英文源文案，由 SwiftUI 自动从 String Catalog 查找。
  - SwiftUI 之外（`AppModel`、枚举展示名、Core 的错误与状态等）使用 `String(localized:)`。Core 内统一传 `bundle: .module`，并传 `locale: AppLocalization.locale(for: .module)`。
  - 自定义组件如果接收静态标签，使用 `LocalizedStringKey` 参数，调用处传字面量；如果组件值还会被嵌入到其他句子中，或来自运行时数据，则保持 `String`，由调用处通过 `String(localized:)` 预本地化。运行时数据一律保持 `String`，不要经过本地化查找。
  - 只包含数字、标识符或分隔符的文本使用 `Text(verbatim:)`，避免产生无意义的翻译 key。
- 稳定身份与显示兜底分离：
  - `Song.artistKey`、`Song.albumKey`、`Album.unknownKey` 等身份键只由原始元数据或固定哨兵值决定，不随界面语言变化。
  - `unknownSafeArtist`、`unknownSafeAlbum`、`unknownSafeTitle`、`displayName` 等展示属性从 Catalog 取本地化兜底。
  - `SynologyParser` 遇到空标题或空歌单名时保留空字符串，不再把某个语言的「未知歌曲」「未命名歌单」写进数据。
- 格式化：
  - `TimeFormatting.totalDuration` 使用 `Duration.UnitsFormatStyle`，由 Foundation 按 Locale 处理小时/分钟和复数。
  - `DateFormatting.relativeDay` 使用 `Date.FormatStyle`，仅「今天/昨天」从 Catalog 取词；`greeting` 的时段问候语从 Catalog 取词。
  - 这些公开格式化函数接受可选 `Locale`，便于测试；默认使用 Core 资源包解析出的语言。
  - `ByteCountFormatter` 仍按系统 Locale 显示缓存大小。

## 文案与翻译约定

- 源语言是英文。新增文案时直接写英文，意图明确的英文源文案就是 key，缺失翻译时自然会回退到英文。
- 如果同一个英文词在不同语境需要不同译文，不要复用同一个 key：调整英文源文案（或增加上下文限定）使 key 唯一。
- 不要拼接翻译片段来组成句子。条件文案、计数文案和含数据的文案都使用完整模板。需要嵌入另一个已本地化文本时，先取得它的 `String`，再作为 `%@` 参数传入完整模板。
- 多参数模板在译文里需要调整语序时使用位置参数（`%1$@`、`%2$lld` 等）。检查脚本会验证占位符类型和参数覆盖。
- 数量短语在 String Catalog 中配置复数：
  - 英语和西班牙语区分 `one` / `other`；简体中文、繁体中文、日语、韩语只需要 `other`。
  - 同一个短语包含两个需要复数的数量时，拆成两个独立的计数片段并用分隔符并列，避免依赖单个 key 同时处理多个变量的复数规则。
  - 「Add all …」的英文/西班牙语单数变体为了自然表达省略了数字参数；这是检查脚本中显式允许的例外。
- 不使用写死的日期格式（例如 `"M月d日"` 或区域 locale），改用 Foundation 的格式化 API。
- 繁体中文按繁体中文用语习惯翻译，不做简繁机械转换；日语、韩语使用简洁的原生 UI 语体；西班牙语使用中性表达并避免不必要的性别化措辞。
- 技术名词和产品名不翻译：`NAS`、`DSM`、`Audio Station`、`QuickConnect`、`Synology`、`LRCLIB`、`SQLite`、`AVPlayer`、`SwiftUI`、`iOS`、`HTTP`、`MB`/`GB`、`FLAC`/`MP3`，以及 `NanoMusic` 品牌名。

常用术语：

| 英文 | 简体中文 | 繁體中文 | 日本語 | 한국어 | Español |
| --- | --- | --- | --- | --- | --- |
| Playlists | 歌单 | 播放清單 | プレイリスト | 재생목록 | Listas de reproducción |
| Favorites | 我喜欢 | 我的最愛 | お気に入り | 즐겨찾기 | Favoritos |
| Artists | 歌手 | 歌手 | アーティスト | 아티스트 | Artistas |
| Albums | 专辑 | 專輯 | アルバム | 앨범 | Álbumes |
| Songs | 歌曲 | 歌曲 | 曲 | 곡 | Canciones |
| Playback queue | 播放队列 | 播放佇列 | 再生キュー | 재생 대기열 | Cola de reproducción |
| Cache | 缓存 | 快取 | キャッシュ | 캐시 | Caché |
| Demo mode | 演示模式 | 示範模式 | デモモード | 데모 모드 | Modo demo |
| Lossless | 无损 | 無損 | ロスレス | 무손실 | Sin pérdida |

## 新增或修改文案

1. 在 SwiftUI 中直接写英文源文案，或按上面的约定使用 `LocalizedStringKey` / `String(localized:)`。
2. 做模拟器构建时传入 `SWIFT_EMIT_LOC_STRINGS=YES`（App target 已开启该设置；命令行传入可同时让本地 Swift Package 目标输出 stringsdata），编译器会把 key 写入 `.stringsdata` 供 Xcode 提取和校验。
3. 在 Xcode 中打开对应的 `.xcstrings` 补充翻译。对于多参数/复数文案，同时补齐所有语言的变体。
4. 运行检查脚本：

```bash
python3 Scripts/check_localizations.py
# 如果刚完成一次带 SWIFT_EMIT_LOC_STRINGS=YES 的构建，可同时检查代码中提取出的 key：
python3 Scripts/check_localizations.py --stringsdata-root build/DerivedData
```

5. 需要人工检查较长语种的换行和截断，尤其是西班牙语和日语/韩语。

### 新增一种语言

1. 在三个 `.xcstrings` 中加入该语言（App、InfoPlist、Core）。XcodeGen 从 String Catalog 自动生成的 `knownRegions` 会包含新语言（重新运行 `xcodegen generate` 后生效）。
2. 在 `SynoMusic/Info.plist` 的 `CFBundleLocalizations` 中加入该语言。
3. 在 Core 的 `AppLanguage` 中加入语言代码、语言解析和 `Locale` 构造规则，并补充 `LocalizationTests`。
4. 补齐全部翻译，运行上面的检查脚本。
5. 更新 `SynoMusicUITests` 的 `testSupportedLanguagesAndEnglishFallback`，增加新语言的界面冒烟断言。
6. 如果新增的语言有地区变体需求，再考虑单独的本地化代码；当前不区分地区变体。

## 测试与验证

- Core 单元测试包含 `LocalizationTests`，覆盖语言解析与回退、Locale 构造、日期和时长格式化、未知歌手/专辑/歌单的本地化显示与稳定身份键；测试使用显式 Locale 避免依赖运行机器的语言环境。
- `Scripts/check_localizations.py` 校验：源语言为英文、源 key 不含中日韩文字、五种目标语言是否齐全、占位符类型和参数是否匹配、复数变体是否完整，以及 InfoPlist 必需 key。传入 `--stringsdata-root` 时还会核对编译器提取的所有 key 是否进入 Catalog。
- 除语言矩阵用例外，UI 测试固定使用英语运行以保持断言稳定；`testSupportedLanguagesAndEnglishFallback` 分别以 `en`、`zh-Hans`、`zh-Hant`、`ja`、`ko`、`es` 和 `fr`（回退英语）启动，验证演示横幅和首页 tab 标签。
- 发布前建议由各语种的母语者复核译文，重点检查术语一致性、语气和界面截断。

