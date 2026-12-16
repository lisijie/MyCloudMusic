import SwiftUI
import SynoMusicCore

struct ProfileView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var showSignOutConfirm = false
    @State private var showClearCacheConfirm = false
    @State private var showClearArtworkConfirm = false
    @State private var showAbout = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                profileCard
                statsRow

                if model.connection.isDemo {
                    demoExplainer
                }

                if !model.recentSongs.isEmpty {
                    recentSection
                }

                serverSection
                playbackSection
                cacheSection
                aboutSection
                footer
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .background(AppTheme.background(scheme).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .alert("退出当前账号？", isPresented: $showSignOutConfirm) {
            Button("退出登录", role: .destructive) {
                Task { await model.signOut() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会清除保存的登录凭据和本地曲库索引，「我喜欢」、最近播放和已缓存音频会保留。")
        }
        .alert("清除歌曲缓存？", isPresented: $showClearCacheConfirm) {
            Button("清除", role: .destructive) {
                model.clearAudioCache()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("已播放并缓存在本机的音频会被删除，之后播放需要重新连接 NAS。")
        }
        .alert("清除封面缓存？", isPresented: $showClearArtworkConfirm) {
            Button("清除", role: .destructive) {
                Task { await model.clearArtworkCache() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("本机保存的歌曲、专辑和歌手封面会被删除。连接 NAS 后会在后台重新下载。")
        }
        .sheet(isPresented: $showAbout) {
            AboutView()
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            PageTitle(title: "我的", subtitle: "管理连接与播放体验")
            Spacer()
            Button {
                showAbout = true
            } label: {
                Image(systemName: "info.circle")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText(scheme))
                    .frame(width: 36, height: 36)
                    .background(AppTheme.elevated(scheme))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 4)
    }

    private var profileCard: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x24131A), Color(hex: 0x3A101B), Color(hex: 0x160D12)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(AppTheme.accent.opacity(0.35))
                .frame(width: 220, height: 220)
                .blur(radius: 60)
                .offset(x: 130, y: -70)

            HStack(spacing: 14) {
                ZStack {
                    LinearGradient(
                        colors: [Color(hex: 0xF55A66), Color(hex: 0x8E1028)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "waveform")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 58, height: 58)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1))

                VStack(alignment: .leading, spacing: 5) {
                    Text(model.connection.isDemo ? "演示模式" : "我的音乐")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                    Text(statusLine)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
                Spacer()
                Text(model.connectionBadge)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.14))
                    .clipShape(Capsule())
            }
            .padding(18)
        }
        .frame(height: 94)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(.white.opacity(0.06), lineWidth: 0.5)
        )
    }

    private var statsRow: some View {
        HStack(spacing: 10) {
            statButton(title: "我喜欢", value: "\(model.favorites.count)") {
                withAnimation(.easeOut(duration: 0.2)) { model.selectedTab = .favorites }
            }
            statButton(title: "最近播放", value: "\(model.recentSongs.count)") {
                withAnimation(.easeOut(duration: 0.2)) { model.selectedTab = .home }
            }
            statButton(title: "歌单", value: "\(model.playlists.count)") {
                withAnimation(.easeOut(duration: 0.2)) { model.selectedTab = .playlists }
            }
        }
    }

    private func statButton(title: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(value)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                Text(title)
                    .font(.system(size: 10))
                    .foregroundStyle(AppTheme.secondaryText(scheme))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 62)
            .cardStyle(scheme, radius: 14)
        }
        .buttonStyle(.plain)
    }

    private var demoExplainer: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "waveform.badge.mic")
                    .foregroundStyle(AppTheme.accent)
                Text("演示模式")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                Spacer()
            }
            Text("当前播放的是应用内实时合成的原创短音频，用于在没有 NAS 的情况下体验界面与播放功能。连接群晖后即可播放你自己的音乐。")
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.secondaryText(scheme))
                .lineSpacing(3)
            Button {
                model.showLogin = true
            } label: {
                Text("连接我的群晖")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(AppTheme.accent)
                    .clipShape(Capsule())
            }
            .buttonStyle(PressableButtonStyle())
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.accent.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("最近播放")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                Spacer()
                Button {
                    model.playAll(model.recentSongs)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "play.fill").font(.system(size: 9, weight: .bold))
                        Text("播放全部")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(AppTheme.accent)
                }
                .buttonStyle(.plain)
            }
            SongList(
                songs: Array(model.recentSongs.prefix(3)),
                context: model.recentSongs,
                showsIndex: false,
                showAlbum: false,
                showMenu: false,
                showDuration: false,
                density: .compact
            )
            .padding(.vertical, 4)
            .cardStyle(scheme, radius: 16)
        }
    }

    private var serverSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionLabel("连接")
            VStack(spacing: 0) {
                Button {
                    model.showLogin = true
                } label: {
                    row(
                        icon: "externaldrive.connected.to.line.below",
                        title: model.connection.isDemo ? "连接群晖 NAS" : "NAS 服务",
                        detail: serverDetail,
                        showsChevron: true
                    )
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("serverRow")

                divider

                Button {
                    Task { await model.refresh() }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 14))
                            .foregroundStyle(AppTheme.secondaryText(scheme))
                            .frame(width: 24)
                        Text("立即同步音乐库")
                            .font(.system(size: 14))
                            .foregroundStyle(AppTheme.primaryText(scheme))
                        Spacer()
                        if model.isSyncing {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("\(model.songs.count) 首")
                                .font(.system(size: 11))
                                .foregroundStyle(AppTheme.tertiaryText(scheme))
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 48)
                }
                .buttonStyle(.plain)
                .disabled(model.isSyncing)

                if model.connection.isConnected {
                    divider
                    Button {
                        showSignOutConfirm = true
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                                .font(.system(size: 14))
                                .foregroundStyle(AppTheme.accent)
                                .frame(width: 24)
                            Text("退出登录")
                                .font(.system(size: 14))
                                .foregroundStyle(AppTheme.accent)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 48)
                    }
                    .buttonStyle(.plain)
                }
            }
            .cardStyle(scheme, radius: 16)
        }
    }

    private var playbackSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionLabel("播放与外观")
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "circle.lefthalf.filled")
                        .font(.system(size: 14))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                        .frame(width: 24)
                    Text("外观")
                        .font(.system(size: 14))
                        .foregroundStyle(AppTheme.primaryText(scheme))
                    Spacer()
                    HStack(spacing: 0) {
                        ForEach(Appearance.allCases) { option in
                            Button {
                                Haptics.tap()
                                model.setAppearance(option)
                            } label: {
                                Text(option.label)
                                    .font(.system(size: 10, weight: model.appearance == option ? .semibold : .regular))
                                    .foregroundStyle(model.appearance == option ? .white : AppTheme.secondaryText(scheme))
                                    .padding(.horizontal, 9)
                                    .frame(height: 26)
                                    .background(model.appearance == option ? AppTheme.accent : Color.clear)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2)
                    .background(AppTheme.elevated(scheme))
                    .clipShape(Capsule())
                }
                .padding(.horizontal, 14)
                .frame(height: 52)

                divider

                row(
                    icon: "waveform",
                    title: "音频质量",
                    detail: "原始码流 · 直连 NAS",
                    showsChevron: false
                )

                divider

                HStack(spacing: 10) {
                    Image(systemName: "text.bubble")
                        .font(.system(size: 14))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("在线补全歌词")
                            .font(.system(size: 14))
                            .foregroundStyle(AppTheme.primaryText(scheme))
                        Text("NAS 缺词时查询 LRCLIB，成功结果会缓存在本机")
                            .font(.system(size: 10))
                            .foregroundStyle(AppTheme.tertiaryText(scheme))
                            .lineLimit(2)
                    }
                    Spacer(minLength: 8)
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { model.onlineLyricsEnabled },
                            set: { model.setOnlineLyricsEnabled($0) }
                        )
                    )
                    .labelsHidden()
                    .tint(AppTheme.accent)
                    .accessibilityIdentifier("onlineLyricsToggle")
                }
                .padding(.horizontal, 14)
                .frame(height: 64)

                divider

                Menu {
                    Button("关闭定时") { model.cancelSleepTimer() }
                    Divider()
                    Button("15 分钟") { model.startSleepTimer(minutes: 15) }
                    Button("30 分钟") { model.startSleepTimer(minutes: 30) }
                    Button("60 分钟") { model.startSleepTimer(minutes: 60) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "moon.zzz")
                            .font(.system(size: 14))
                            .foregroundStyle(AppTheme.secondaryText(scheme))
                            .frame(width: 24)
                        Text("睡眠定时")
                            .font(.system(size: 14))
                            .foregroundStyle(AppTheme.primaryText(scheme))
                        Spacer()
                        if model.sleepTimerEnd != nil {
                            TimelineView(.periodic(from: .now, by: 1)) { _ in
                                Text(sleepTimerLabel)
                                    .font(.system(size: 11, design: .rounded).monospacedDigit())
                                    .foregroundStyle(AppTheme.accent)
                            }
                        } else {
                            Text(sleepTimerLabel)
                                .font(.system(size: 11))
                                .foregroundStyle(AppTheme.tertiaryText(scheme))
                        }
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9))
                            .foregroundStyle(AppTheme.tertiaryText(scheme))
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 48)
                }
            }
            .cardStyle(scheme, radius: 16)
        }
    }

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionLabel("关于")
            VStack(spacing: 0) {
                Button {
                    showAbout = true
                } label: {
                    row(icon: "info.circle", title: "关于纳米音乐", detail: "版本 \(appVersion)", showsChevron: true)
                }
                .buttonStyle(.plain)
            }
            .cardStyle(scheme, radius: 16)
        }
    }

    private var cacheSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionLabel("本地缓存")
            VStack(spacing: 0) {
                Menu {
                    ForEach(AudioCacheLimitOption.allCases) { option in
                        Button {
                            Haptics.tap()
                            model.setAudioCacheLimit(option.rawValue)
                        } label: {
                            Label(
                                option.label,
                                systemImage: model.audioCacheLimitBytes == option.rawValue
                                    ? "checkmark"
                                    : "internaldrive"
                            )
                        }
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "internaldrive")
                            .font(.system(size: 14))
                            .foregroundStyle(AppTheme.secondaryText(scheme))
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("缓存大小")
                                .font(.system(size: 14))
                                .foregroundStyle(AppTheme.primaryText(scheme))
                            Text("播放过的歌曲会保存在本机，超出后自动清理最久未播放的歌曲")
                                .font(.system(size: 10))
                                .foregroundStyle(AppTheme.tertiaryText(scheme))
                                .lineLimit(2)
                        }
                        Spacer(minLength: 8)
                        Text(cacheUsageText)
                            .font(.system(size: 11, design: .rounded).monospacedDigit())
                            .foregroundStyle(AppTheme.accent)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9))
                            .foregroundStyle(AppTheme.tertiaryText(scheme))
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 62)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("audioCacheSizeMenu")

                divider

                HStack(spacing: 10) {
                    Image(systemName: model.isCachingArtwork ? "arrow.down.circle" : "photo.on.rectangle")
                        .font(.system(size: 14))
                        .foregroundStyle(model.isCachingArtwork ? AppTheme.accent : AppTheme.secondaryText(scheme))
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("离线封面")
                            .font(.system(size: 14))
                            .foregroundStyle(AppTheme.primaryText(scheme))
                        Text(artworkCacheStatusText)
                            .font(.system(size: 10))
                            .foregroundStyle(model.artworkCacheError == nil
                                ? AppTheme.tertiaryText(scheme)
                                : AppTheme.accent)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 8)
                    Text(ByteFormatting.fileSize(model.artworkCacheUsedBytes))
                        .font(.system(size: 11, design: .rounded).monospacedDigit())
                        .foregroundStyle(AppTheme.accent)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 56)

                divider

                Button {
                    model.scheduleLibraryArtwork(force: true)
                } label: {
                    Label("刷新全部封面", systemImage: "arrow.clockwise")
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .padding(.horizontal, 14)
                }
                .disabled(!model.connection.isConnected || model.connection.isDemo || model.isSyncing)

                divider

                Button {
                    showClearArtworkConfirm = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "photo.badge.minus")
                            .font(.system(size: 14))
                            .foregroundStyle(model.artworkCacheCompleted == 0
                                ? AppTheme.tertiaryText(scheme)
                                : AppTheme.accent)
                            .frame(width: 24)
                        Text("清除封面缓存")
                            .font(.system(size: 14))
                            .foregroundStyle(model.artworkCacheCompleted == 0
                                ? AppTheme.tertiaryText(scheme)
                                : AppTheme.primaryText(scheme))
                        Spacer()
                        Text("\(model.artworkCacheCompleted) 张")
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.tertiaryText(scheme))
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(model.artworkCacheCompleted == 0)
                .accessibilityIdentifier("clearArtworkCache")

                divider

                Button {
                    showClearCacheConfirm = true
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "trash")
                            .font(.system(size: 14))
                            .foregroundStyle(model.cachedSongs.isEmpty
                                ? AppTheme.tertiaryText(scheme)
                                : AppTheme.accent)
                            .frame(width: 24)
                        Text("清除歌曲缓存")
                            .font(.system(size: 14))
                            .foregroundStyle(model.cachedSongs.isEmpty
                                ? AppTheme.tertiaryText(scheme)
                                : AppTheme.primaryText(scheme))
                        Spacer()
                        Text("\(model.cachedSongs.count) 首")
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.tertiaryText(scheme))
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(model.cachedSongs.isEmpty)
                .accessibilityIdentifier("clearAudioCache")
            }
            .cardStyle(scheme, radius: 16)
        }
    }

    private var footer: some View {
        VStack(spacing: 4) {
            Text("纳米音乐 · 你的群晖私有云音乐")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(AppTheme.tertiaryText(scheme))
            Text("非官方客户端，与群晖科技（Synology）无关联")
                .font(.system(size: 9))
                .foregroundStyle(AppTheme.tertiaryText(scheme).opacity(0.8))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(AppTheme.secondaryText(scheme))
            .padding(.leading, 4)
    }

    private func row(icon: String, title: String, detail: String, showsChevron: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundStyle(AppTheme.secondaryText(scheme))
                .frame(width: 24)
            Text(title)
                .font(.system(size: 14))
                .foregroundStyle(AppTheme.primaryText(scheme))
            Spacer()
            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.tertiaryText(scheme))
                .lineLimit(1)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .contentShape(Rectangle())
    }

    private var divider: some View {
        Rectangle()
            .fill(AppTheme.separator(scheme))
            .frame(height: 0.5)
            .padding(.leading, 48)
    }

    private var statusLine: String {
        switch model.connection {
        case .connected(_, let server):
            return model.serverDescription ?? server
        case .demo:
            return "原创合成音频 · 无需 NAS"
        case .connecting:
            return "正在连接 NAS…"
        case .failed(let message):
            return message
        case .unconfigured:
            return "还没有连接音乐库"
        }
    }

    private var serverDetail: String {
        switch model.connection {
        case .connected(_, let server):
            return server
        case .demo:
            return "演示模式"
        case .connecting:
            return "连接中…"
        case .failed:
            return "连接失败"
        case .unconfigured:
            return "未连接"
        }
    }

    private var sleepTimerLabel: String {
        guard let end = model.sleepTimerEnd else { return "未开启" }
        let remaining = max(0, Int(end.timeIntervalSinceNow))
        return String(format: "%d:%02d", remaining / 60, remaining % 60)
    }

    private var cacheUsageText: String {
        "\(ByteFormatting.fileSize(model.audioCacheUsedBytes)) / \(ByteFormatting.fileSize(model.audioCacheLimitBytes))"
    }

    private var artworkCacheStatusText: String {
        if let error = model.artworkCacheError, !error.isEmpty {
            return error
        }
        if model.isCachingArtwork {
            return "正在保存 \(model.artworkCacheCompleted)/\(model.artworkCacheTotal) · 失败 \(model.artworkCacheFailures)"
        }
        if model.artworkCacheTotal > 0 {
            return "已保存 \(model.artworkCacheCompleted)/\(model.artworkCacheTotal) · 失败 \(model.artworkCacheFailures)"
        }
        return "连接 NAS 后自动保存歌曲、专辑和歌手封面"
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }
}

private enum AudioCacheLimitOption: Int64, CaseIterable, Identifiable {
    case megabytes200 = 209_715_200
    case megabytes500 = 524_288_000
    case gigabytes1 = 1_073_741_824
    case gigabytes2 = 2_147_483_648
    case gigabytes5 = 5_368_709_120

    var id: Int64 { rawValue }

    var label: String {
        switch self {
        case .megabytes200: return "200 MB"
        case .megabytes500: return "500 MB（默认）"
        case .gigabytes1: return "1 GB"
        case .gigabytes2: return "2 GB"
        case .gigabytes5: return "5 GB"
        }
    }
}

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 14) {
                        AppBrandIconView(cornerRadius: 20)
                            .frame(width: 88, height: 88)
                            .accessibilityHidden(true)

                        VStack(spacing: 4) {
                            Text("纳米音乐")
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .foregroundStyle(AppTheme.primaryText(scheme))
                            Text("版本 1.0.0")
                                .font(.system(size: 11))
                                .foregroundStyle(AppTheme.tertiaryText(scheme))
                        }
                    }
                    .padding(.top, 10)

                    Text("一个为群晖 NAS 打造的原生 iOS 音乐播放器。界面与交互参考网易云音乐，所有音频直接来自你的 DiskStation。")
                        .font(.system(size: 13))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)
                        .padding(.horizontal, 22)

                    VStack(spacing: 0) {
                        infoRow("播放引擎", "AVPlayer · 后台播放 · 锁屏控制")
                        divider
                        infoRow("本地缓存", "默认 500 MB · LRU 自动清理")
                        divider
                        infoRow("音乐服务", "Synology Audio Station Web API")
                        divider
                        infoRow("在线歌词", "LRCLIB（可选）")
                        divider
                        infoRow("界面", "SwiftUI · Observation")
                        divider
                        infoRow("最低系统", "iOS 17.0")
                    }
                    .cardStyle(scheme, radius: 16)

                    Text("本应用为非官方客户端，与群晖科技（Synology）无关联。音乐版权归原作者所有，请仅播放你合法拥有的音乐。")
                        .font(.system(size: 10))
                        .foregroundStyle(AppTheme.tertiaryText(scheme))
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                        .padding(.horizontal, 24)

                    Text("Made for your own cloud.")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(AppTheme.tertiaryText(scheme).opacity(0.7))
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 30)
            }
            .background(AppTheme.background(scheme).ignoresSafeArea())
            .navigationTitle("关于")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func infoRow(_ title: String, _ detail: String) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(AppTheme.primaryText(scheme))
            Spacer()
            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.tertiaryText(scheme))
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
    }

    private var divider: some View {
        Rectangle().fill(AppTheme.separator(scheme)).frame(height: 0.5).padding(.leading, 14)
    }
}
