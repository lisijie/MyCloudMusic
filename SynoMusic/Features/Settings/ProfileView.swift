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
        .alert("Sign out of the current account?", isPresented: $showSignOutConfirm) {
            Button("Sign out", role: .destructive) {
                Task { await model.signOut() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This clears your saved sign-in credentials and local library index. Favorites, recently played songs, and cached audio are kept.")
        }
        .alert("Clear song cache?", isPresented: $showClearCacheConfirm) {
            Button("Clear", role: .destructive) {
                model.clearAudioCache()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Audio that has been played and cached on this device will be deleted; playback will require reconnecting to the NAS afterward.")
        }
        .alert("Clear artwork cache?", isPresented: $showClearArtworkConfirm) {
            Button("Clear", role: .destructive) {
                Task { await model.clearArtworkCache() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Songs, album and artist artwork saved on this device will be deleted. After connecting to the NAS, they will be downloaded again in the background.")
        }
        .sheet(isPresented: $showAbout) {
            AboutView()
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            PageTitle(title: "My", subtitle: "Manage connections and playback experience")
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
                    Text(model.connection.isDemo ? "Demo mode" : "My Music")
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
            statButton(title: "Favorites", value: "\(model.favorites.count)") {
                withAnimation(.easeOut(duration: 0.2)) { model.selectedTab = .favorites }
            }
            statButton(title: "Recently Played", value: "\(model.recentSongs.count)") {
                withAnimation(.easeOut(duration: 0.2)) { model.selectedTab = .home }
            }
            statButton(title: "Playlists", value: "\(model.playlists.count)") {
                withAnimation(.easeOut(duration: 0.2)) { model.selectedTab = .playlists }
            }
        }
    }

    private func statButton(title: LocalizedStringKey, value: String, action: @escaping () -> Void) -> some View {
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
                Text("Demo mode")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText(scheme))
                Spacer()
            }
            Text("The current audio is a short original clip synthesized live in the app, so you can try the interface and playback without a NAS. Connect to Synology to play your own music.")
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.secondaryText(scheme))
                .lineSpacing(3)
            Button {
                model.showLogin = true
            } label: {
                Text("Connect to my Synology")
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

    private var serverSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionLabel("Connect")
            VStack(spacing: 0) {
                Button {
                    model.showLogin = true
                } label: {
                    row(
                        icon: "externaldrive.connected.to.line.below",
                        title: model.connection.isDemo
                            ? String(localized: "Connect to Synology NAS")
                            : String(localized: "NAS service"),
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
                        Text("Sync Music Library Now")
                            .font(.system(size: 14))
                            .foregroundStyle(AppTheme.primaryText(scheme))
                        Spacer()
                        if model.isSyncing {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("\(model.songs.count) songs")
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
                            Text("Sign out")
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
            sectionLabel("Playback & Appearance")
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "circle.lefthalf.filled")
                        .font(.system(size: 14))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                        .frame(width: 24)
                    Text("Appearance")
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
                    title: String(localized: "Audio quality"),
                    detail: String(localized: "Raw bitstream · Direct NAS connection"),
                    showsChevron: false
                )

                divider

                HStack(spacing: 10) {
                    Image(systemName: "text.bubble")
                        .font(.system(size: 14))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Complete Lyrics Online")
                            .font(.system(size: 14))
                            .foregroundStyle(AppTheme.primaryText(scheme))
                        Text("When lyrics are missing from the NAS, LRCLIB is queried; successful results are cached on this device")
                            .font(.system(size: 10))
                            .foregroundStyle(AppTheme.tertiaryText(scheme))
                            .lineLimit(2)
                    }
                    Spacer(minLength: 8)
                    Toggle(
                        isOn: Binding(
                            get: { model.onlineLyricsEnabled },
                            set: { model.setOnlineLyricsEnabled($0) }
                        )
                    ) { EmptyView() }
                    .labelsHidden()
                    .tint(AppTheme.accent)
                    .accessibilityIdentifier("onlineLyricsToggle")
                }
                .padding(.horizontal, 14)
                .frame(height: 64)

                divider

                Menu {
                    Button("Turn off timer") { model.cancelSleepTimer() }
                    Divider()
                    Button("15 minutes") { model.startSleepTimer(minutes: 15) }
                    Button("30 minutes") { model.startSleepTimer(minutes: 30) }
                    Button("60 minutes") { model.startSleepTimer(minutes: 60) }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "moon.zzz")
                            .font(.system(size: 14))
                            .foregroundStyle(AppTheme.secondaryText(scheme))
                            .frame(width: 24)
                        Text("Sleep Timer")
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
            sectionLabel("About")
            VStack(spacing: 0) {
                Button {
                    showAbout = true
                } label: {
                    row(icon: "info.circle", title: String(localized: "About NanoMusic"), detail: String(localized: "Version \(appVersion)"), showsChevron: true)
                }
                .buttonStyle(.plain)
            }
            .cardStyle(scheme, radius: 16)
        }
    }

    private var cacheSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionLabel("Local Cache")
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
                            Text("Cache Size")
                                .font(.system(size: 14))
                                .foregroundStyle(AppTheme.primaryText(scheme))
                            Text("Played songs are saved on this device; once over the limit, the least recently played songs are automatically removed")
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
                        Text("Offline cover art")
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
                    Label("Refresh All Artwork", systemImage: "arrow.clockwise")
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
                        Text("Clear Artwork Cache")
                            .font(.system(size: 14))
                            .foregroundStyle(model.artworkCacheCompleted == 0
                                ? AppTheme.tertiaryText(scheme)
                                : AppTheme.primaryText(scheme))
                        Spacer()
                        Text("\(model.artworkCacheCompleted) covers")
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
                        Text("Clear Song Cache")
                            .font(.system(size: 14))
                            .foregroundStyle(model.cachedSongs.isEmpty
                                ? AppTheme.tertiaryText(scheme)
                                : AppTheme.primaryText(scheme))
                        Spacer()
                        Text("\(model.cachedSongs.count) songs")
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
            Text("NanoMusic · Your private Synology cloud music")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(AppTheme.tertiaryText(scheme))
            Text("Unofficial client, not affiliated with Synology")
                .font(.system(size: 9))
                .foregroundStyle(AppTheme.tertiaryText(scheme).opacity(0.8))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
    }

    private func sectionLabel(_ text: LocalizedStringKey) -> some View {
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
            return String(localized: "Original synthesized audio · No NAS required")
        case .connecting:
            return String(localized: "Connecting to NAS…")
        case .failed(let message):
            return message
        case .unconfigured:
            return String(localized: "No music library connected yet")
        }
    }

    private var serverDetail: String {
        switch model.connection {
        case .connected(_, let server):
            return server
        case .demo:
            return String(localized: "Demo mode")
        case .connecting:
            return String(localized: "Connecting…")
        case .failed:
            return String(localized: "Connection failed")
        case .unconfigured:
            return String(localized: "Not Connected")
        }
    }

    private var sleepTimerLabel: String {
        guard let end = model.sleepTimerEnd else { return String(localized: "Off") }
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
            return String(localized: "Saving \(model.artworkCacheCompleted)/\(model.artworkCacheTotal) · Failed: \(model.artworkCacheFailures)")
        }
        if model.artworkCacheTotal > 0 {
            return String(localized: "Saved \(model.artworkCacheCompleted)/\(model.artworkCacheTotal) · Failed \(model.artworkCacheFailures)")
        }
        return String(localized: "Automatically saves song, album, and artist cover art after connecting to NAS.")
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
        case .megabytes500: return String(localized: "500 MB (default)")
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
                            Text("NanoMusic")
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .foregroundStyle(AppTheme.primaryText(scheme))
                            Text("Version 1.0.0")
                                .font(.system(size: 11))
                                .foregroundStyle(AppTheme.tertiaryText(scheme))
                        }
                    }
                    .padding(.top, 10)

                    Text("A native iOS music player built for Synology NAS. Its interface and interactions are inspired by NetEase Cloud Music, and all audio comes directly from your DiskStation.")
                        .font(.system(size: 13))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)
                        .padding(.horizontal, 22)

                    VStack(spacing: 0) {
                        infoRow("Playback Engine", "AVPlayer · Background playback · Lock screen controls")
                        divider
                        infoRow("Local Cache", "Default 500 MB · automatic LRU cleanup")
                        divider
                        infoRow("Music service", "Synology Audio Station Web API")
                        divider
                        infoRow("Online Lyrics", "LRCLIB (optional)")
                        divider
                        infoRow("Interface", "SwiftUI · Observation")
                        divider
                        infoRow("Minimum OS", "iOS 17.0")
                    }
                    .cardStyle(scheme, radius: 16)

                    Text("This app is an unofficial client and is not affiliated with Synology Inc. Music copyright belongs to the original creators; please only play music you legally own.")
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
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }

    private func infoRow(_ title: LocalizedStringKey, _ detail: LocalizedStringKey) -> some View {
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
