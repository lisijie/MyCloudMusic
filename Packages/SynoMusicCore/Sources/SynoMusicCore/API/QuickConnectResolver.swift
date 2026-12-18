import CryptoKit
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(Security)
import Security
#endif

/// Resolves a Synology QuickConnect ID into a verified DSM base URL.
///
/// QuickConnect first advertises direct LAN/WAN endpoints. Every endpoint is
/// checked with DSM's ping-pong endpoint before use. If none responds, the
/// resolver asks Synology's regional control host for a relay tunnel.
enum QuickConnectResolver {
    static let globalEndpoint = URL(string: "https://global.quickconnect.to/Serv.php")!
    static let chinaEndpoint = URL(string: "https://global.quickconnect.cn/Serv.php")!
    static let pingPath = "/webman/pingpong.cgi"

    private static let httpsPortalID = "dsm_portal_https"
    private static let httpPortalID = "dsm_portal"

    struct Candidate: Sendable, Equatable {
        var url: URL
        var rank: Int
        var order: Int
    }

    struct Environment: Decodable, Sendable {
        var controlHost: String?
        var relayRegion: String?

        enum CodingKeys: String, CodingKey {
            case controlHost = "control_host"
            case relayRegion = "relay_region"
        }
    }

    struct ExternalAddresses: Decodable, Sendable {
        var ip: String?
        var ipv6: String?
    }

    struct IPv6Address: Decodable, Sendable {
        var address: String?
        var scope: String?
    }

    struct NetworkInterface: Decodable, Sendable {
        var ip: String?
        var ipv6: [IPv6Address]?
    }

    struct Server: Decodable, Sendable {
        var ddns: String?
        var fqdn: String?
        var external: ExternalAddresses?
        var interfaces: [NetworkInterface]?
        var serverID: String?

        enum CodingKeys: String, CodingKey {
            case ddns
            case fqdn
            case external
            case interfaces = "interface"
            case serverID
        }
    }

    struct SmartDNS: Decodable, Sendable {
        var host: String?
        var lan: [String]?
        var lanv6: [String]?
    }

    struct Service: Decodable, Sendable {
        var port: Int?
        var extPort: Int?
        var relayIP: String?
        var relayIPv6: String?
        var relayPort: Int?
        var relayDNS: String?
        var httpsIP: String?
        var httpsPort: Int?

        enum CodingKeys: String, CodingKey {
            case port
            case extPort = "ext_port"
            case relayIP = "relay_ip"
            case relayIPv6 = "relay_ipv6"
            case relayPort = "relay_port"
            case relayDNS = "relay_dn"
            case httpsIP = "https_ip"
            case httpsPort = "https_port"
        }
    }

    struct Entry: Decodable, Sendable {
        var command: String?
        var errno: Int?
        var env: Environment?
        var server: Server?
        var service: Service?
        var smartDNS: SmartDNS?
        var sites: [String]?
        var id: String?

        enum CodingKeys: String, CodingKey {
            case command
            case errno
            case env
            case server
            case service
            case smartDNS = "smartdns"
            case sites
            case id
        }
    }

    private struct PingResponse: Decodable {
        var success: Bool
        var ezid: String?
    }

    /// Resolves and probes every direct endpoint, then falls back to a relay.
    static func resolve(
        quickConnectID rawID: String,
        allowSelfSignedCertificates: Bool
    ) async throws -> URL {
        let quickConnectID = try normalizedID(rawID)
        let rawHost = rawID.lowercased()
        let prefersChina = rawHost.contains(".quickconnect.cn")
            || (!rawHost.contains(".quickconnect.to")
                && Locale.current.region?.identifier == "CN")
        let entries = try await fetchServerInfo(
            quickConnectID: quickConnectID,
            prefersChina: prefersChina
        )
        let serverID = entries.compactMap(\.server?.serverID).first ?? quickConnectID

        let direct = candidates(from: entries)
        if let candidate = await probe(
            direct,
            serverID: serverID,
            allowSelfSignedCertificates: allowSelfSignedCertificates,
            timeout: 5
        ) {
            return candidate.url
        }

        let advertisedRelay = relayCandidates(from: entries)
        if let candidate = await probe(
            advertisedRelay,
            serverID: serverID,
            allowSelfSignedCertificates: allowSelfSignedCertificates,
            timeout: 6
        ) {
            return candidate.url
        }

        let tunnelEntries = try await requestTunnels(
            quickConnectID: quickConnectID,
            entries: entries
        )
        let tunnelCandidates = relayCandidates(from: tunnelEntries)
        if let candidate = await probe(
            tunnelCandidates,
            serverID: serverID,
            allowSelfSignedCertificates: allowSelfSignedCertificates,
            timeout: 8
        ) {
            return candidate.url
        }

        throw SynologyError.transport(
            String(localized: "QuickConnect found the NAS, but the current network cannot establish a direct connection or a relay. Make sure the NAS is online and QuickConnect is enabled", bundle: .module, locale: AppLocalization.locale(for: .module))
        )
    }

    /// Accepts an ID as well as common pasted forms such as
    /// `https://my-nas.quickconnect.to/`.
    static func normalizedID(_ raw: String) throws -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            throw SynologyError.invalidConfiguration(String(localized: "Enter your QuickConnect ID.", bundle: .module, locale: AppLocalization.locale(for: .module)))
        }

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
              value.unicodeScalars.allSatisfy({ allowed.contains($0) }),
              value.count <= 64 else {
            throw SynologyError.invalidConfiguration(
                String(localized: "Invalid QuickConnect ID format. Enter the ID shown in the DSM control panel.", bundle: .module, locale: AppLocalization.locale(for: .module))
            )
        }
        return value
    }

    static func decodeEntries(from data: Data) throws -> [Entry] {
        let decoder = JSONDecoder()
        if let entries = try? decoder.decode([Entry].self, from: data) {
            return entries
        }
        return [try decoder.decode(Entry.self, from: data)]
    }

    static func candidates(from entries: [Entry]) -> [Candidate] {
        var result: [Candidate] = []
        var seen: Set<String> = []
        var order = 0

        func append(
            host rawHost: String?,
            port rawPort: Int?,
            useHTTPS: Bool,
            rank: Int
        ) {
            guard let host = cleanHost(rawHost), let port = validPort(rawPort),
                  let url = makeURL(host: host, port: port, useHTTPS: useHTTPS),
                  seen.insert(url.absoluteString).inserted else {
                return
            }
            result.append(Candidate(url: url, rank: rank, order: order))
            order += 1
        }

        for (index, entry) in entries.enumerated() {
            guard let server = entry.server, let service = entry.service else { continue }
            let useHTTPS: Bool
            if let id = entry.id {
                useHTTPS = id == httpsPortalID
            } else {
                useHTTPS = index == 0
            }
            let base = useHTTPS ? 0 : 100
            let servicePort = service.port
            let externalPort = usableExternalPort(service)

            for interface in server.interfaces ?? [] {
                if let ip = cleanHost(interface.ip) {
                    if isPrivateIPv4(ip) {
                        append(host: ip, port: servicePort, useHTTPS: useHTTPS, rank: base)
                    } else {
                        append(host: ip, port: servicePort, useHTTPS: useHTTPS, rank: base + 11)
                        append(host: ip, port: externalPort, useHTTPS: useHTTPS, rank: base + 12)
                    }
                }

                for ipv6 in interface.ipv6 ?? [] {
                    guard let address = cleanHost(ipv6.address),
                          !address.lowercased().hasPrefix("fe80:") else { continue }
                    let rank = (ipv6.scope == "link") ? base + 1 : base + 9
                    append(host: address, port: servicePort, useHTTPS: useHTTPS, rank: rank)
                    if ipv6.scope != "link" {
                        append(host: address, port: externalPort, useHTTPS: useHTTPS, rank: rank + 1)
                    }
                }
            }

            append(host: server.fqdn, port: servicePort, useHTTPS: useHTTPS, rank: base + 4)
            append(host: server.fqdn, port: externalPort, useHTTPS: useHTTPS, rank: base + 5)
            append(host: server.ddns, port: servicePort, useHTTPS: useHTTPS, rank: base + 5)
            append(host: server.ddns, port: externalPort, useHTTPS: useHTTPS, rank: base + 6)

            if let smartDNS = entry.smartDNS {
                append(host: smartDNS.host, port: servicePort, useHTTPS: useHTTPS, rank: base + 6)
                append(host: smartDNS.host, port: externalPort, useHTTPS: useHTTPS, rank: base + 7)
                for host in smartDNS.lan ?? [] {
                    append(host: host, port: servicePort, useHTTPS: useHTTPS, rank: base + 2)
                }
                for host in smartDNS.lanv6 ?? [] {
                    append(host: host, port: servicePort, useHTTPS: useHTTPS, rank: base + 3)
                }
            }

            let external = server.external
            append(host: external?.ipv6, port: servicePort, useHTTPS: useHTTPS, rank: base + 8)
            append(host: external?.ipv6, port: externalPort, useHTTPS: useHTTPS, rank: base + 9)
            append(host: external?.ip, port: servicePort, useHTTPS: useHTTPS, rank: base + 10)
            append(host: external?.ip, port: externalPort, useHTTPS: useHTTPS, rank: base + 11)

            append(host: service.httpsIP, port: service.httpsPort ?? servicePort, useHTTPS: true, rank: 12)
        }

        return result.sorted {
            $0.rank == $1.rank ? $0.order < $1.order : $0.rank < $1.rank
        }
    }

    static func relayCandidates(from entries: [Entry]) -> [Candidate] {
        var result: [Candidate] = []
        var seen: Set<String> = []
        var order = 0

        func append(host: String?, port: Int?, useHTTPS: Bool, rank: Int) {
            guard let host = cleanHost(host), let port = validPort(port),
                  let url = makeURL(host: host, port: port, useHTTPS: useHTTPS),
                  seen.insert(url.absoluteString).inserted else {
                return
            }
            result.append(Candidate(url: url, rank: rank, order: order))
            order += 1
        }

        for (index, entry) in entries.enumerated() {
            guard let service = entry.service else { continue }
            let useHTTPS: Bool
            if let id = entry.id {
                useHTTPS = id == httpsPortalID
            } else {
                useHTTPS = index == 0
            }
            let base = useHTTPS ? 300 : 340
            append(host: service.relayIP, port: service.relayPort, useHTTPS: useHTTPS, rank: base)
            append(host: service.relayDNS, port: service.relayPort, useHTTPS: useHTTPS, rank: base + 1)
            append(host: service.relayIPv6, port: service.relayPort, useHTTPS: useHTTPS, rank: base + 2)
        }

        return result.sorted {
            $0.rank == $1.rank ? $0.order < $1.order : $0.rank < $1.rank
        }
    }

    static func isExpectedPingResponse(_ data: Data, serverID: String) -> Bool {
        guard let response = try? JSONDecoder().decode(PingResponse.self, from: data),
              response.success else {
            return false
        }
        guard let ezid = response.ezid, !ezid.isEmpty else {
            // A few older DSM builds omit `ezid`; `success` is still a valid
            // signal because the endpoint was discovered through QuickConnect.
            return true
        }
        let expected = Insecure.MD5.hash(data: Data(serverID.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
        return ezid.caseInsensitiveCompare(expected) == .orderedSame
    }

    // MARK: - QuickConnect control service

    static func lookupEndpoints(prefersChina: Bool) -> [URL] {
        prefersChina
            ? [chinaEndpoint, globalEndpoint]
            : [globalEndpoint, chinaEndpoint]
    }

    private static func fetchServerInfo(
        quickConnectID: String,
        prefersChina: Bool
    ) async throws -> [Entry] {
        let body = try serverInfoBody(quickConnectID: quickConnectID)
        var endpoints = lookupEndpoints(prefersChina: prefersChina)
        var checked: Set<String> = []
        var lastError: Error?

        for _ in 0..<6 {
            guard let endpoint = endpoints.first(where: {
                checked.insert($0.absoluteString).inserted
            }) else { break }
            do {
                let data = try await post(body, to: endpoint)
                let entries = try decodeEntries(from: data)
                let usable = entries.filter { $0.server != nil && $0.service != nil }
                if !usable.isEmpty {
                    if usable.allSatisfy({ ($0.errno ?? 0) != 0 }) {
                        throw SynologyError.invalidConfiguration(
                            String(localized: "The QuickConnect ID is invalid, or the NAS is currently offline", bundle: .module, locale: AppLocalization.locale(for: .module))
                        )
                    }
                    return usable
                }
                let errorCodes = entries.compactMap(\.errno).filter { $0 != 0 }
                if !errorCodes.isEmpty {
                    if errorCodes.contains(4) {
                        throw SynologyError.invalidConfiguration(
                            String(localized: "QuickConnect ID not found. Check the ID in the DSM Control Panel.", bundle: .module, locale: AppLocalization.locale(for: .module))
                        )
                    }
                    throw SynologyError.invalidConfiguration(
                        String(localized: "The QuickConnect ID is invalid, or the NAS is currently offline", bundle: .module, locale: AppLocalization.locale(for: .module))
                    )
                }

                for site in entries.flatMap({ $0.sites ?? [] }) {
                    guard let host = cleanHost(site), !host.contains("/") else { continue }
                    if let https = URL(string: "https://\(host)/Serv.php") {
                        endpoints.append(https)
                    }
                }
            } catch {
                lastError = error
            }
        }

        if let lastError = lastError as? SynologyError {
            throw lastError
        }
        throw SynologyError.invalidConfiguration(String(localized: "The QuickConnect ID is invalid, or the NAS is currently offline", bundle: .module, locale: AppLocalization.locale(for: .module)))
    }

    private static func requestTunnels(
        quickConnectID: String,
        entries: [Entry]
    ) async throws -> [Entry] {
        let portals: [(id: String, env: Environment?)] = entries.enumerated().map { index, entry in
            let id = entry.id ?? (index == 0 ? httpsPortalID : httpPortalID)
            return (id, entry.env)
        }
        var controlHosts: [String] = []
        for portal in portals {
            if let host = cleanHost(portal.env?.controlHost), !controlHosts.contains(host) {
                controlHosts.append(host)
            }
        }
        guard !controlHosts.isEmpty else {
            throw SynologyError.transport(String(localized: "QuickConnect did not return a relay control server", bundle: .module, locale: AppLocalization.locale(for: .module)))
        }

        var tunnelEntries: [Entry] = []
        for portal in portals {
            let body = try JSONSerialization.data(withJSONObject: [
                "command": "request_tunnel",
                "version": 1,
                "serverID": quickConnectID,
                "id": portal.id
            ])
            let endpointOrder = portal.id == httpsPortalID
                ? ["https", "http"]
                : ["http", "https"]

            for host in controlHosts {
                for scheme in endpointOrder {
                    guard let endpoint = URL(string: "\(scheme)://\(host)/Serv.php") else { continue }
                    guard let data = try? await post(body, to: endpoint, timeout: 12) else { continue }
                    guard let entries = try? decodeEntries(from: data) else { continue }
                    let usable = entries.filter { entry in
                        guard let service = entry.service else { return false }
                        return cleanHost(service.relayIP) != nil
                            || cleanHost(service.relayIPv6) != nil
                            || cleanHost(service.relayDNS) != nil
                    }
                    if !usable.isEmpty {
                        tunnelEntries.append(contentsOf: usable.map { entry in
                            var entry = entry
                            entry.id = entry.id ?? portal.id
                            return entry
                        })
                        break
                    }
                }
                if !tunnelEntries.isEmpty { break }
            }
            if !tunnelEntries.isEmpty { break }
        }

        guard !tunnelEntries.isEmpty else {
            throw SynologyError.transport(String(localized: "The QuickConnect relay service is temporarily unavailable", bundle: .module, locale: AppLocalization.locale(for: .module)))
        }
        return tunnelEntries
    }

    private static func serverInfoBody(quickConnectID: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            [
                "version": 1,
                "command": "get_server_info",
                "stop_when_error": false,
                "stop_when_success": false,
                "id": httpsPortalID,
                "serverID": quickConnectID,
                "is_gofile": false
            ],
            [
                "version": 1,
                "command": "get_server_info",
                "stop_when_error": false,
                "stop_when_success": false,
                "id": httpPortalID,
                "serverID": quickConnectID,
                "is_gofile": false
            ]
        ])
    }

    private static func post(
        _ body: Data,
        to url: URL,
        timeout: TimeInterval = 30
    ) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.timeoutInterval = timeout
        request.setValue("text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("SynoMusic/1.0 (iOS)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw SynologyError.malformedResponse(String(localized: "QuickConnect returned an invalid response", bundle: .module, locale: AppLocalization.locale(for: .module)))
            }
            guard (200...299).contains(http.statusCode) else {
                throw SynologyError.http(status: http.statusCode)
            }
            return data
        } catch let error as SynologyError {
            throw error
        } catch let error as URLError where error.code == .cancelled {
            throw SynologyError.cancelled
        } catch {
            throw SynologyError.transport(String(localized: "QuickConnect: \(error.localizedDescription)", bundle: .module, locale: AppLocalization.locale(for: .module)))
        }
    }

    // MARK: - Reachability

    private static func probe(
        _ candidates: [Candidate],
        serverID: String,
        allowSelfSignedCertificates: Bool,
        timeout: TimeInterval
    ) async -> Candidate? {
        guard !candidates.isEmpty else { return nil }

        let delegate = QuickConnectProbeTrustDelegate(
            allowedHosts: Set(candidates.compactMap(\.url.host)),
            allowSelfSigned: allowSelfSignedCertificates
        )
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout + 2
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        configuration.httpAdditionalHeaders = ["User-Agent": "SynoMusic/1.0 (iOS)"]
        let session = URLSession(
            configuration: configuration,
            delegate: delegate,
            delegateQueue: nil
        )

        let best: Candidate? = await withTaskGroup(
            of: Candidate?.self,
            returning: Candidate?.self
        ) { group in
            for candidate in candidates {
                group.addTask {
                    var components = URLComponents(url: candidate.url, resolvingAgainstBaseURL: false)
                    components?.path = pingPath
                    components?.queryItems = [
                        URLQueryItem(name: "action", value: "cors"),
                        URLQueryItem(name: "quickconnect", value: "true")
                    ]
                    guard let url = components?.url else { return nil }
                    var request = URLRequest(url: url)
                    request.timeoutInterval = timeout
                    guard let (data, response) = try? await session.data(for: request),
                          let http = response as? HTTPURLResponse,
                          http.statusCode == 200,
                          isExpectedPingResponse(data, serverID: serverID) else {
                        return nil
                    }
                    return candidate
                }
            }

            var current: Candidate?
            for await candidate in group {
                guard let candidate else { continue }
                if current == nil || candidate.rank < current!.rank {
                    current = candidate
                }
            }
            return current
        }
        session.invalidateAndCancel()
        return best
    }

    private static func makeURL(host: String, port: Int, useHTTPS: Bool) -> URL? {
        let scheme = useHTTPS ? "https" : "http"
        let urlHost = host.contains(":") ? "[\(host)]" : host
        if (useHTTPS && port == 443) || (!useHTTPS && port == 80) {
            return URL(string: "\(scheme)://\(urlHost)")
        }
        return URL(string: "\(scheme)://\(urlHost):\(port)")
    }

    private static func cleanHost(_ raw: String?) -> String? {
        guard var value = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty,
              value.uppercased() != "NULL",
              value != "::",
              value != "0.0.0.0",
              value != "127.0.0.1" else {
            return nil
        }
        if value.hasPrefix("["), value.hasSuffix("]") {
            value.removeFirst()
            value.removeLast()
        }
        return value
    }

    private static func validPort(_ port: Int?) -> Int? {
        guard let port, (1...65535).contains(port) else { return nil }
        return port
    }

    private static func usableExternalPort(_ service: Service) -> Int? {
        guard let port = validPort(service.extPort), port != service.port else { return nil }
        return port
    }

    private static func isPrivateIPv4(_ host: String) -> Bool {
        let octets = host.split(separator: ".").compactMap { Int($0) }
        guard octets.count == 4 else { return false }
        return octets[0] == 10
            || octets[0] == 127
            || (octets[0] == 169 && octets[1] == 254)
            || (octets[0] == 172 && (16...31).contains(octets[1]))
            || (octets[0] == 192 && octets[1] == 168)
    }
}

/// QuickConnect endpoints are selected from Synology's signed discovery
/// response. A user who opted in may also accept DSM's self-signed certificate
/// on one of those exact endpoint hosts.
private final class QuickConnectProbeTrustDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    private let allowedHosts: Set<String>
    private let allowSelfSigned: Bool

    init(allowedHosts: Set<String>, allowSelfSigned: Bool) {
        self.allowedHosts = allowedHosts
        self.allowSelfSigned = allowSelfSigned
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              allowSelfSigned,
              allowedHosts.contains(challenge.protectionSpace.host) else {
            completionHandler(.performDefaultHandling, nil)
            return
        }

        var error: CFError?
        if SecTrustEvaluateWithError(trust, &error) {
            completionHandler(.performDefaultHandling, nil)
        } else {
            completionHandler(.useCredential, URLCredential(trust: trust))
        }
    }
}
