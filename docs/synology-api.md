# 群晖接口文档

本文记录汐音当前客户端实际发出的群晖请求及其解析规则。路径和版本以源码为依据，实际部署值由 NAS 的 API 发现响应决定。

## DSM Web API 请求约定

- 直连使用配置中的协议、主机和端口。QuickConnect 使用探测选中的 NAS 地址。以下 Web API 路径均相对于该地址。
- 先调用 `SYNO.API.Info.query`。后续请求优先使用发现结果中的 `path`，并将目标版本限制在 `minVersion` 到 `maxVersion` 之间。没有对应记录时使用表中的路径和版本。客户端解析 `requestFormat`，HTTP 方法和编码由各调用点决定。
- 每个 Web API 请求都包含 `api`、`method`、`version`。GET 使用 URL 查询串，POST 使用 UTF-8 表单 `application/x-www-form-urlencoded`，包括公共字段和会话参数。
- 需要会话的请求发送 `_sid`。有令牌时同时发送 `SynoToken` 和 `X-SYNO-TOKEN` 请求头，封面 URL 只包含查询参数。JSON 调用使用共享 Cookie 存储。
- JSON 响应通常形如 `{"success":true,"data":{...}}`。下表中的返回字段均相对于 `data`。显式的 `success:false` 从 `error.code` 取错误码。

## 接口发现、认证和诊断

| API | HTTP / method | 路径 | 目标版本 | 业务参数 | 返回及用途 |
| --- | --- | --- | --- | --- | --- |
| `SYNO.API.Info` | GET `query` | `/webapi/query.cgi` | 1 | `query` 为本文列出的八个 DSM API 名称，以逗号分隔 | 以 API 名为键，读取 `path`、`minVersion`、`maxVersion` 和可选的 `requestFormat` |
| `SYNO.API.Auth` | POST `login` | `/webapi/auth.cgi` | 6 | `account`、`passwd`、`session=AudioStation`、`format=cookie`、`enable_syno_token=yes`、`device_name=SynoMusic`，有两步验证码时加 `otp_code` | 读取 `sid` 和可选的 `synotoken` 或 `syno_token` |
| `SYNO.API.Auth` | POST `logout` | `/webapi/auth.cgi` | 6 | `session=AudioStation`，携带当前会话 | 退出远端会话。即使请求失败，客户端仍清理本地连接状态 |
| `SYNO.AudioStation.Info` | GET `getinfo` | `/webapi/AudioStation/info.cgi` | 2 | 无额外参数 | 返回原始 `data`，用于登录后的可达性检查和连接诊断 |

发现请求和登录无需已有会话。发现结果必须包含 `SYNO.AudioStation.Song`，否则客户端停止登录。登录返回可解析但为空的 `sid` 时，客户端尝试读取名为 `id` 的 Cookie。登录后的 `getinfo` 失败不会使登录失败。

## 曲库与歌单

`library` 取当前设置中的 `shared`（共享音乐库，默认）或 `personal`（个人音乐库）。表中的 `additional` 固定为 `song_tag,song_audio,song_rating`。本节请求均需会话。

| API | 回退路径 | 目标版本 |
| --- | --- | --- |
| `SYNO.AudioStation.Song` | `/webapi/AudioStation/song.cgi` | 3 |
| `SYNO.AudioStation.Playlist` | `/webapi/AudioStation/playlist.cgi` | 3 |

| API | HTTP / method | 业务参数 | 返回及用途 |
| --- | --- | --- | --- |
| Song | GET `list` | `offset`、`limit`、`additional`、`library` | 拉取一页歌曲，应用同步时从 `offset=0` 开始，每页请求 500 首 |
| Playlist | GET `list` | `offset=0`、`limit=-1`、`additional`、`library` | 拉取歌单列表 |
| Playlist | GET `getinfo` | `id` 为歌单 ID，另传 `offset=0`、`limit=-1`、`additional`、`library` | 拉取歌单内的歌曲 |
| Playlist | POST `create` | `name`、`library` | 创建空歌单，客户端必须读到非空 `id` |
| Playlist | POST `rename` | `id`、`name` | 修改歌单名称 |
| Playlist | POST `updatesongs` | `id`、`offset`、`limit`、`songs` | 替换歌单歌曲，`songs` 为按目标顺序排列的歌曲 ID，以逗号分隔。清空时传空字符串 |
| Playlist | POST `delete` | `id` | 删除歌单 |

### 客户端读取的字段

- 歌曲数组可来自 `songs` 或 `song`，也可位于 `playlist` 或 `result` 对象内，客户端也接受直接返回数组。分页读取 `offset`，总数依次取 `total`、`count`、本页解析后的歌曲数。
- 歌曲 ID 取 `id`、`song_id` 或 `track_id`。客户端读取标题、路径、音轨号、碟号、年份、流派、格式及封面 ID。歌手、专辑歌手和专辑优先使用 `additional.song_tag`，时长、码率、编码和评分会读取 `song_audio` 或 `song_rating` 中的对应字段。
- 歌单集合支持 `playlists` 数组、`playlist` 数组或单对象，以及直接返回的数组。歌单读取 `id`、`name` 或 `title`、曲目数、智能歌单标识与封面歌曲 ID。

### 歌单写入顺序

1. 创建带歌曲的歌单时先执行 `create`。写入歌曲失败时尝试用 `delete` 清理新歌单。
2. 同时修改名称和歌曲时先执行 `rename`。后续歌曲写入失败时，改名可能已经生效。
3. 每次整表替换先执行 `getinfo`，用解析出的当前歌曲数作为 `limit`。空歌单用 `offset=-1`，其余用 `offset=0`。

## 歌词、封面和音频流

本节请求均为 GET，需要会话。表中的参数放在 URL 查询串中。

| API | method | 回退路径 | 目标版本 | 业务参数 | 响应 |
| --- | --- | --- | --- | --- | --- |
| `SYNO.AudioStation.Lyrics` | `getlyrics` | `/webapi/AudioStation/lyrics.cgi` | 2 | `id` 为歌曲 ID | 歌词文本，可为 LRC 或纯文本 |
| `SYNO.AudioStation.Cover` | `getsongcover` | `/webapi/AudioStation/cover.cgi` | 3 | `id` 为歌曲 ID，可选 `size` | 图片字节 |
| `SYNO.AudioStation.Cover` | `getcover` | 同上 | 3 | `view=default`、`album_name`、`album_artist_name` | 专辑封面图片 |
| `SYNO.AudioStation.Cover` | `getcover` | 同上 | 3 | `view=default`、`artist_name` | 歌手图片 |
| `SYNO.AudioStation.Stream` | `stream` | `/webapi/AudioStation/stream.cgi/0.{ext}` | 2 | `id` 为歌曲 ID，`_dc` 为 Unix 时间戳（秒） | 原始音频字节 |
| `SYNO.AudioStation.Stream` | `transcode` | `/webapi/AudioStation/stream.cgi/0.mp3` | 1 | 同 `stream`，另加 `format=mp3`、`bitrate=320000` | MP3 音频字节 |

- 歌词请求超时为 4 秒。客户端支持非 JSON 的 UTF-8 文本、JSON `data` 字符串、`data.playlist.lyrics` 或 `lyric`，以及 `data` 中的 `lyrics`、`lyric`、`text`。
- 音频 URL 在发现得到的路径或回退 CGI 路径后追加 `0.{ext}`。直接播放使用文件扩展名或编码名，扩展名无效时使用 `mp3`。遇到客户端标记为需要转码的格式（如 APE）时请求 MP3。CUE 分轨使用 Audio Station 为每个分轨分配的歌曲 ID。

## QuickConnect

在仓库根目录运行 `python3 Scripts/audio_station_cli.py`，依次输入 QuickConnect ID、DSM 账号和密码。脚本探测可用的 NAS 地址并登录，随后按编号调用接口并打印响应。开启两步验证的账号可加 `--otp`。本地模拟模式使用 `--mock`。

使用 QuickConnect ID 连接时，客户端在 DSM API 发现之前调用以下接口。这些请求不携带 DSM 账号、密码或会话。

| HTTP / 接口 | 请求 | 响应及用途 |
| --- | --- | --- |
| POST `https://global.quickconnect.to/Serv.php` 或 `https://global.quickconnect.cn/Serv.php` | JSON 数组，含 HTTPS 和 HTTP 门户两条 `get_server_info` 命令 | 读取 `server`、`service`、`smartdns` 以构建候选地址，使用 `env.control_host` 和 `sites` 处理控制服务回退 |
| GET `/webman/pingpong.cgi` | 向候选地址发送 `action=cors&quickconnect=true` | 要求 HTTP 200 和 JSON `success:true`。返回非空 `ezid` 时须匹配 `server.serverID`（缺失则用 QuickConnect ID）的 MD5 十六进制值，大小写不限 |
| POST `{scheme}://{control_host}/Serv.php` | JSON 对象，包含 `command=request_tunnel`、`version=1`、`serverID` 和门户 `id` | 读取 `service.relay_ip`、`relay_ipv6`、`relay_dn`、`relay_port`，构建并探测中继候选 |

两个控制请求均发送 JSON 正文，使用 `Content-Type: text/plain; charset=utf-8` 和 `Accept: application/json`。发现正文如下，`serverID` 为规范化后的 QuickConnect ID。

```json
[
  {"version":1,"command":"get_server_info","id":"dsm_portal_https","serverID":"example-id","stop_when_error":false,"stop_when_success":false,"is_gofile":false},
  {"version":1,"command":"get_server_info","id":"dsm_portal","serverID":"example-id","stop_when_error":false,"stop_when_success":false,"is_gofile":false}
]
```

客户端依次探测直连候选、发现响应已提供的中继候选、`request_tunnel` 返回的中继候选。探测成功后选用该候选的协议、主机和端口作为 DSM Web API 基址。

## 错误处理

| 条件 | 客户端行为 |
| --- | --- |
| 普通 Web API HTTP 401 或 403 | 作为认证错误处理 |
| DSM `error.code` 为 106、107、119 | 作为会话过期处理 |
| 登录时 DSM 错误码为 400–408 | 作为认证错误处理。403 对应需要 OTP，404 对应 OTP 错误或过期 |
| 歌单写入收到 DSM 错误码 105 或 160，或 HTTP 403 | 提示当前账号没有歌单写入权限 |
| JSON 响应显式返回 `success:false`，且未命中以上映射 | 报告 API 错误。缺少 `error.code` 时使用 `-1` |

## 源码参考

- [DSM 客户端与请求构造](../Packages/SynoMusicCore/Sources/SynoMusicCore/API/SynologyClient.swift)
- [API 名称与默认版本](../Packages/SynoMusicCore/Sources/SynoMusicCore/API/AudioStationAPI.swift)
- [歌曲、歌单、歌词与认证字段解析](../Packages/SynoMusicCore/Sources/SynoMusicCore/API/SynologyParser.swift)
- [QuickConnect 解析与探测](../Packages/SynoMusicCore/Sources/SynoMusicCore/API/QuickConnectResolver.swift)
- [错误码及提示](../Packages/SynoMusicCore/Sources/SynoMusicCore/API/SynologyError.swift)
