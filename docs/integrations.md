# 系统集成

## 统一播放命令

NanoMusic 将外部播放请求统一为 nanomusic://play URL。支持的命令包括：

- dailyMix 播放当天的每日推荐
- favorites 播放喜欢的音乐
- roam 开始智能漫游
- playlist 按名称查找并播放歌单

App、Siri 快捷指令和桌面小组件都调用同一个入口。命令最终交给 AppModel 建立播放队列，因此播放来源、播放记录和常听统计保持一致。

## Siri 与快捷指令

App Intents 提供每日推荐、喜欢的音乐和智能漫游快捷指令。指定歌单可以在快捷指令编辑器中选择命令并填入歌单名称。

快捷短语示例：

- 播放我的每日推荐
- 播放我喜欢的音乐
- 开始智能随机播放

## 桌面小组件

WidgetKit target 为 NanoMusic 提供小号和中号组件。组件显示三个快捷入口：

- Daily
- Liked
- Roam

组件只负责发出 URL 命令，不在扩展进程中访问 NAS 或复制播放器逻辑。点击后由 NanoMusic App 负责加载曲库、建立队列和播放。

## 当前边界

- 小组件目前显示固定快捷入口，尚未展示实时封面、当前歌曲和播放进度。
- Siri 和小组件触发播放时需要启动 NanoMusic App。
- CarPlay 与 NAS 数据备份尚未实现。
