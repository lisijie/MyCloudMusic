import CryptoKit
import Foundation

extension ServerConfiguration {
    /// Stable, opaque identity shared by persistent media caches.
    /// Authentication sessions and resolved QuickConnect endpoints are deliberately excluded.
    public var mediaCacheNamespace: String {
        let serverIdentity: String
        if let quickConnectID, !quickConnectID.isEmpty {
            serverIdentity = "quickconnect:\(quickConnectID.lowercased())"
        } else {
            serverIdentity = "\(useHTTPS ? "https" : "http"):\(host.lowercased()):\(port)"
        }
        let identity = [serverIdentity, account, library].joined(separator: "\u{1F}")
        return SHA256.hash(data: Data(identity.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}
