import SwiftUI
import SynoMusicCore

struct ServerLoginView: View {
    private enum ConnectionMethod: String, CaseIterable {
        case quickConnect
        case address

        var title: String {
            switch self {
            case .quickConnect: return "QuickConnect"
            case .address: return String(localized: "Server Address")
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
    private let portPlaceholder = "5000"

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
            .navigationTitle("Connect to Synology NAS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { close() }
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
                    Text("Connect your music library")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(AppTheme.primaryText(scheme))
                    Text("Audio streams directly from the NAS to this device")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.secondaryText(scheme))
                }
            }
        }
    }

    private var addressSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Connection method")

            Picker("Connection method", selection: $connectionMethod) {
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
                        TextField("e.g. my-nas", text: $quickConnectID)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("quickConnectID")
                    }
                }
                .appCard(scheme)

                Text("You can check this in DSM under Control Panel → External Access → QuickConnect. Domestic and international QuickConnect are selected automatically, with a direct LAN connection tried first.")
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 4)

                if !quickConnectID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   normalizedQuickConnectID(quickConnectID) == nil {
                    Text("Invalid ID format. Only letters, numbers, hyphens, and underscores are allowed.")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                        .padding(.leading, 4)
                }
            } else {
                VStack(spacing: 0) {
                    fieldRow(icon: "network", label: "Address") {
                        TextField("192.168.1.10 or nas.local", text: $host)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .multilineTextAlignment(.trailing)
                    }
                    divider
                    fieldRow(icon: "number", label: "Port") {
                        TextField(portPlaceholder, text: $port)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                    }
                    divider
                    HStack {
                        Label("Use HTTPS", systemImage: "lock")
                            .font(.system(size: 14))
                            .foregroundStyle(AppTheme.primaryText(scheme))
                        Spacer()
                        Toggle(isOn: $useHTTPS) { EmptyView() }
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

                Text("You can check the actual port in DSM under Control Panel → Network → DSM Ports.")
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
                    .padding(.leading, 4)
            }
        }
    }

    private var accountSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("DSM account")
            VStack(spacing: 0) {
                fieldRow(icon: "person", label: "Account") {
                    TextField("DSM username", text: $account)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.username)
                        .multilineTextAlignment(.trailing)
                }
                divider
                fieldRow(icon: "key", label: "Password") {
                    SecureField("DSM password", text: $password)
                        .textContentType(.password)
                        .multilineTextAlignment(.trailing)
                }
            }
            .appCard(scheme)

            if model.savedConfiguration != nil {
                Text("Connection details saved. The address and account will be filled in automatically when you reconnect.")
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
                    .padding(.leading, 4)
            }
        }
    }

    private var otpSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("Two-step verification")
            VStack {
                fieldRow(icon: "lock.rotation", label: "Verification Code") {
                    TextField("6-digit dynamic verification code", text: $otpCode)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .multilineTextAlignment(.trailing)
                }
            }
            .appCard(scheme)
            Text("Two-step verification is enabled for this account. Enter the 6-digit code from your authenticator app.")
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
                    Text("Advanced options")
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
                            Text("Allow self-signed certificates")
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
                        Text("Music library")
                            .font(.system(size: 14))
                            .foregroundStyle(AppTheme.primaryText(scheme))
                        Text("The shared music library usually corresponds to the “shared folder” in Audio Station; the personal music library shows only music uploaded by the current account.")
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.tertiaryText(scheme))
                            .fixedSize(horizontal: false, vertical: true)
                        Picker("Music library", selection: $library) {
                            Text("Shared").tag("shared")
                            Text("Personal").tag("personal")
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(14)

                    divider

                    Toggle(isOn: $rememberPassword) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Remember Password")
                                .font(.system(size: 14))
                                .foregroundStyle(AppTheme.primaryText(scheme))
                            Text("Your password is saved in the system keychain for automatic connection next time.")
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
                Text(isConnecting ? "Connecting…" : "Connect")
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
                        Text("No NAS? Try Demo mode first")
                    }
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(AppTheme.accent)
                }
                .disabled(isStartingDemo)
            }

            if let config = model.savedConfiguration {
                Text("Last connected: \(config.displayAddress) · \(config.account)")
                    .font(.system(size: 11))
                    .foregroundStyle(AppTheme.tertiaryText(scheme))
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var tips: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Before you connect")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.secondaryText(scheme))
            tip("Audio Station is installed and open in DSM Package Center")
            tip("The current DSM account has Audio Station access")
            if connectionMethod == .quickConnect {
                tip("QuickConnect is enabled on the NAS and the ID entered matches the control panel")
                tip("Keep the NAS online; on a local network it prefers a direct connection, and external networks can automatically use a relay")
            } else {
                tip("The phone and NAS are on the same local network, or connected via a VPN / reverse proxy")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.elevated(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func tip(_ text: LocalizedStringKey) -> some View {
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

    private func sectionTitle(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(AppTheme.secondaryText(scheme))
            .padding(.leading, 4)
    }

    private func fieldRow<Trailing: View>(
        icon: String,
        label: LocalizedStringKey,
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
            return String(localized: "Used for sign-in and API requests; for audio streaming with a self-signed certificate, using a trusted certificate is still recommended.")
        }
        return String(localized: "Used for sign-in and API requests; for audio streaming with a self-signed certificate, using HTTP or a trusted certificate is still recommended.")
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
                errorMessage = String(localized: "Invalid QuickConnect ID format. Enter the ID shown in the DSM control panel.")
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
            errorMessage = String(localized: "Invalid port number. Enter a number between 1 and 65535.")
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
