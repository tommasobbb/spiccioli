import Foundation
import Network

/// Whether the device has a network, each time that changes: after "Sei offline" the app syncs
/// again as soon as the network is back, without waiting for a pull or the next launch.
enum NetworkWatch {
    static func paths() -> AsyncStream<Bool> {
        AsyncStream { continuation in
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { continuation.yield($0.status == .satisfied) }
            continuation.onTermination = { _ in monitor.cancel() }
            monitor.start(queue: DispatchQueue(label: "dev.spiccioli.network"))
        }
    }
}
