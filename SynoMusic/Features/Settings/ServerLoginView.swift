import SwiftUI
import SynoMusicCore

struct ServerLoginView: View {
    private enum ConnectionMethod: String, CaseIterable {
        case quickConnect
        case address

        var title: String {
            switch self {
            case .quickConnect: return "QuickConnect"
            case .address: return "服务器地址"
            }
        }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var connectionMethod: ConnectionMethod = .quickConnect
    @State private var quickConnectID = ""
    @State private var host = ""
    @State private var port = "5000"
    @State private var useHTTPS = false
    @State private var account = ""
    @State private var password = ""
    @State private var otpCode = ""
    @State private var rememberPassword = true
    @State private var allowSelfSigned = false
    @State private var library = "shared"
    @State private var showAdvanced = false
    @State private var isConnecting = false
    @State private var errorMessage: String?
    @State private var requiresOTP = false
    @State private var didPrefill = false
    @State private var isStartingDemo = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header

                    addressSection
                    accountSection
                    advancedSection

                    if requiresOTP {
                        otpSection
                    }

                    if let errorMessage {
                        errorBanner(errorMessage)
                    }

                    connectButton

                    secondaryActions

                    tips
                }
                .padding(.horizontal, 20)
                .padding(.top, 10)
                .padding(.bottom, 40)
                .disabled(isConnecting)
            }
            .background(AppTheme.background(scheme).ignoresSafeArea())
            .navigationTitle("连接群晖 NAS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { close() }
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear(perform: prefill)
        }
        .presentationDragIndicator(.visible)
        .dismissKeyboardOnTapOutside()
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "externaldrive.connected.to.line.below")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(
                        LinearGradient(
                            colors: [Color(hex: 0xF55A66), Color(hex: 0x9B1230)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("连接你的音乐库")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(AppTheme.primaryText(scheme))
                    Text("音频从 NAS 直接串流到这台设备")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                }
            }
        }
    }

    private var addressSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("连接方式")

            Picker("连接方式", selection: $connectionMethod) {
                ForEach(ConnectionMethod.allCases, id: \.self) { method in
                    Text(method.title).tag(method)
                }
            }
            .pickerStyle(.segmented)
            .padding(4)
            .background(AppTheme.card(scheme))
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))

            if connectionMethod == .quickConnect {
                VStack(spacing: 0) {
                    fieldRow(icon: "link", label: "QuickConnect ID") {
                        TextField("例如 my-nas", text: $quickConnectID)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("quickConnectID")
                    }
                }
                .appCard(scheme)

                Text("可在 DSM「控制面板 → 外部访问 → QuickConnect」中查看。国内与国际 QuickConnect 会自动选择，优先尝试局域网直连。")
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 4)

                if !quickConnectID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   normalizedQuickConnectID(quickConnectID) == nil {
                    Text("ID 格式不正确，只能包含字母、数字、连字符或下划线。")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                        .padding(.leading, 4)
                }
            } else {
                VStack(spacing: 0) {
                    fieldRow(icon: "network", label: "地址") {
                        TextField("192.168.1.10 或 nas.local", text: $host)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .multilineTextAlignment(.trailing)
                    }
                    divider
                    fieldRow(icon: "number", label: "端口") {
                        TextField("5000", text: $port)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    divider
                    HStack {
                        Label("使用 HTTPS", systemImage: "lock")
                            .font(.system(size: 14))
                            .foregroundStyle(AppTheme.primaryText(scheme))
                        Spacer()
                        Toggle("", isOn: $useHTTPS)
                            .labelsHidden()
                            .tint(AppTheme.accent)
                            .onChange(of: useHTTPS) { _, newValue in
                                if port == "5000" || port == "5001" {
                                    port = newValue ? "5001" : "5000"
                                }
                            }
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 48)
                }
                .appCard(scheme)

                Text("在 DSM「控制面板 → 网络 → DSM 端口」可以查看实际端口。")
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
                    .padding(.leading, 4)
            }
        }
    }

    private var accountSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("DSM 账号")
            VStack(spacing: 0) {
                fieldRow(icon: "person", label: "账号") {
                    TextField("DSM 用户名", text: $account)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.username)
                        .multilineTextAlignment(.trailing)
                }
                divider
                fieldRow(icon: "key", label: "密码") {
                    SecureField("DSM 密码", text: $password)
                        .textContentType(.password)
                        .multilineTextAlignment(.trailing)
                }
            }
            .appCard(scheme)

            if model.savedConfiguration != nil {
                Text("已保存连接信息，重新连接时会自动填充地址与账号。")
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
                    .padding(.leading, 4)
            }
        }
    }

    private var otpSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("两步验证")
            VStack {
                fieldRow(icon: "lock.rotation", label: "动态码") {
                    TextField("6 位动态验证码", text: $otpCode)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .multilineTextAlignment(.trailing)
                }
            }
            .appCard(scheme)
            Text("该账号启用了两步验证，请输入身份验证器中的 6 位验证码。")
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.tertiaryText(scheme))
                .padding(.leading, 4)
        }
    }

    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showAdvanced.toggle()
                }
            } label: {
                HStack {
                    Text("高级选项")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                    Spacer()
                    Image(systemName: showAdvanced ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AppTheme.tertiaryText(scheme))
                }
            }
            .buttonStyle(.plain)

            if showAdvanced {
                VStack(spacing: 0) {
                    Toggle(isOn: $allowSelfSigned) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("允许自签名证书")
                                .font(.system(size: 14))
                                .foregroundStyle(AppTheme.primaryText(scheme))
                            Text(selfSignedCertificateDetail)
                                .font(.system(size: 11))
                                .foregroundStyle(AppTheme.tertiaryText(scheme))
                        }
                    }
                    .tint(AppTheme.accent)
                    .padding(14)

                    divider

                    VStack(alignment: .leading, spacing: 8) {
                        Text("音乐库")
                            .font(.system(size: 14))
                            .foregroundStyle(AppTheme.primaryText(scheme))
                        Text("共享音乐库通常对应 Audio Station 的「共享文件夹」，个人音乐库只显示当前账号上传的音乐。")
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.tertiaryText(scheme))
                            .fixedSize(horizontal: false, vertical: true)
                        Picker("音乐库", selection: $library) {
                            Text("共享").tag("shared")
                            Text("个人").tag("personal")
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(14)

                    divider

                    Toggle(isOn: $rememberPassword) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("记住密码")
                                .font(.system(size: 14))
                                .foregroundStyle(AppTheme.primaryText(scheme))
                            Text("密码保存在系统钥匙串中，用于下次自动连接")
                                .font(.system(size: 11))
                                .foregroundStyle(AppTheme.tertiaryText(scheme))
                        }
                    }
                    .tint(AppTheme.accent)
                    .padding(14)
                }
                .appCard(scheme)
            }
        }
    }

    private var connectButton: some View {
        Button {
            connect()
        } label: {
            HStack(spacing: 8) {
                if isConnecting {
                    ProgressView().tint(.white)
                }
                Text(isConnecting ? "正在连接…" : "连接")
                    .font(.system(size: 16, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(canConnect ? AppTheme.accent : AppTheme.accent.opacity(0.4))
            .clipShape(Capsule())
        }
        .buttonStyle(PressableButtonStyle())
        .disabled(!canConnect || isConnecting)
    }

    private var secondaryActions: some View {
        VStack(spacing: 10) {
            if !model.connection.isDemo {
                Button {
                    Task {
                        isStartingDemo = true
                        await model.startDemo()
                        isStartingDemo = false
                        dismiss()
                    }
                } label: {
                    HStack(spacing: 6) {
                        if isStartingDemo {
                            ProgressView().controlSize(.small)
                        }
                        Text("没有 NAS？先体验演示模式")
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AppTheme.accent)
                }
                .disabled(isStartingDemo)
            }

            if let config = model.savedConfiguration {
                Text("上次连接：\(config.displayAddress) · \(config.account)")
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var tips: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("连接前请确认")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.secondaryText(scheme))
            tip("已在 DSM 套件中心安装并打开 Audio Station")
            tip("当前 DSM 账号拥有 Audio Station 访问权限")
            if connectionMethod == .quickConnect {
                tip("NAS 已启用 QuickConnect，且填写的 ID 与控制面板一致")
                tip("NAS 保持在线；局域网内会优先直连，外部网络可自动走中继")
            } else {
                tip("手机与 NAS 处于同一局域网，或已通过 VPN / 反向代理连通")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.elevated(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func tip(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Circle()
                .fill(AppTheme.tertiaryText(scheme))
                .frame(width: 3, height: 3)
                .padding(.top, 5)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(AppTheme.tertiaryText(scheme))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(AppTheme.secondaryText(scheme))
            .padding(.leading, 4)
    }

    private func fieldRow<Trailing: View>(
        icon: String,
        label: String,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(AppTheme.tertiaryText(scheme))
                .frame(width: 18)
            Text(label)
                .font(.system(size: 14))
                .foregroundStyle(AppTheme.primaryText(scheme))
            trailing()
                .font(.system(size: 14))
                .foregroundStyle(AppTheme.primaryText(scheme))
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
    }

    private var divider: some View {
        Rectangle()
            .fill(AppTheme.separator(scheme))
            .frame(height: 0.5)
            .padding(.leading, 42)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(AppTheme.secondaryText(scheme))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var canConnect: Bool {
        let hasDestination: Bool
        switch connectionMethod {
        case .quickConnect:
            hasDestination = normalizedQuickConnectID(quickConnectID) != nil
        case .address:
            hasDestination = !host.trimmingCharacters(in: .whitespaces).isEmpty
                && Int(port) != nil
        }
        return hasDestination
            && !account.trimmingCharacters(in: .whitespaces).isEmpty
            && !password.isEmpty
    }

    private var selfSignedCertificateDetail: String {
        if connectionMethod == .quickConnect {
            return "用于登录与接口请求；自签名证书下的音频串流仍建议改为受信任证书"
        }
        return "用于登录与接口请求；自签名证书下的音频串流仍建议改用 HTTP 或受信任证书"
    }

    private func prefill() {
        guard !didPrefill else { return }
        didPrefill = true
        guard let config = model.savedConfiguration else { return }
        if let savedID = config.quickConnectID, !savedID.isEmpty {
            connectionMethod = .quickConnect
            quickConnectID = savedID
        } else {
            connectionMethod = .address
        }
        host = config.host
        port = String(config.port)
        useHTTPS = config.useHTTPS
        account = config.account
        allowSelfSigned = config.allowSelfSignedCertificates
        library = config.library
        password = model.storedPassword() ?? ""
    }

    private func connect() {
        if connectionMethod == .quickConnect {
            guard let id = normalizedQuickConnectID(quickConnectID) else {
                errorMessage = "QuickConnect ID 格式不正确，请输入 DSM 控制面板中显示的 ID"
                return
            }
            let config = ServerConfiguration(
                host: id,
                port: 5001,
                useHTTPS: true,
                account: account.trimmingCharacters(in: .whitespacesAndNewlines),
                allowSelfSignedCertificates: allowSelfSigned,
                displayName: nil,
                quickConnectID: id,
                library: library
            )
            performConnect(with: config)
            return
        }

        var hostValue = host.trimmingCharacters(in: .whitespacesAndNewlines)
        var portValue = Int(port)
        var httpsValue = useHTTPS

        // Accept pasted addresses such as http://nas.local:5000 or https://mynas.example.com.
        if hostValue.contains("://") || hostValue.contains(":") {
            let candidate = hostValue.contains("://") ? hostValue : "http://\(hostValue)"
            if let url = URL(string: candidate), let parsedHost = url.host {
                hostValue = parsedHost
                if let parsedPort = url.port {
                    portValue = parsedPort
                    port = String(parsedPort)
                }
                if url.scheme == "https" {
                    httpsValue = true
                    useHTTPS = true
                    if url.port == nil, port == "5000" {
                        portValue = 5001
                        port = "5001"
                    }
                }
            }
        }

        guard let portValue, (1...65535).contains(portValue) else {
            errorMessage = "端口号无效，请输入 1–65535 之间的数字"
            return
        }
        let config = ServerConfiguration(
            host: hostValue,
            port: portValue,
            useHTTPS: httpsValue,
            account: account.trimmingCharacters(in: .whitespacesAndNewlines),
            allowSelfSignedCertificates: allowSelfSigned,
            displayName: nil,
            library: library
        )
        performConnect(with: config)
    }

    private func performConnect(with config: ServerConfiguration) {
        isConnecting = true
        errorMessage = nil
        Task {
            do {
                try await model.connect(
                    config: config,
                    password: password,
                    otpCode: requiresOTP ? otpCode : nil,
                    rememberPassword: rememberPassword
                )
                dismiss()
            } catch {
                if let synologyError = error as? SynologyError,
                   case .authentication(let code, _) = synologyError,
                   code == 403 || code == 404 {
                    requiresOTP = true
                }
                errorMessage = error.localizedDescription
                isConnecting = false
            }
        }
    }

    private func normalizedQuickConnectID(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if value.contains("://"), let url = URL(string: value), let host = url.host {
            value = host
        } else {
            value = value.split(separator: "/", maxSplits: 1).first.map(String.init) ?? value
        }
        let lower = value.lowercased()
        for suffix in [".quickconnect.to", ".quickconnect.cn"] where lower.hasSuffix(suffix) {
            value = String(value.dropLast(suffix.count))
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        guard !value.isEmpty,
              value.count <= 64,
              value.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            return nil
        }
        return value
    }

    private func close() {
        model.showLogin = false
        dismiss()
    }
}

private extension View {
    func appCard(_ scheme: ColorScheme) -> some View {
        background(AppTheme.card(scheme))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(AppTheme.separator(scheme), lineWidth: 0.5)
            )
    }
}
