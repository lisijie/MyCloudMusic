# 系统集成

## 统一播放命令

NanoMusic 将外部播放请求统一为 nanomusic://play URL。支持的命令包括：

- dailyMix 播放当天的每日推荐
- favorites 播放喜欢的音乐
- roam 开始智能漫游
- playlist 按名称查找并播放歌单

App 和 Siri 快捷指令都调用同一个入口。命令最终交给 AppModel 建立播放队列，因此播放来源、播放记录和常听统计保持一致。

## Siri 与快捷指令

App Intents 提供每日推荐、喜欢的音乐和智能漫游快捷指令。指定歌单可以在快捷指令编辑器中选择命令并填入歌单名称。

快捷短语示例：

- 播放我的每日推荐
- 播放我喜欢的音乐
- 开始智能随机播放

## 当前边界

- Siri 触发播放时需要启动 NanoMusic App。
- CarPlay 与 NAS 数据备份尚未实现。
