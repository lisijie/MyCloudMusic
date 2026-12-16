import Foundation
import Network

@MainActor
final class NetworkConnectivity {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.yunxi.music.network-path")

    private(set) var isWiFi = false

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let isWiFi = path.status == .satisfied && path.usesInterfaceType(.wifi)
            Task { @MainActor [weak self] in
                self?.isWiFi = isWiFi
            }
        }
        monitor.start(queue: queue)
    }

    deinit {
        monitor.cancel()
    }
}
