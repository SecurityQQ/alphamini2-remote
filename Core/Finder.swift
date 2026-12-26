import Foundation
import Observation

struct FoundRobot: Identifiable, Hashable {
    let id: String
    let host: String
    var name: String { id == "TEST-STANDIN" ? "Test stand-in (not a real robot)" : "Robot " + id.suffix(4) }
}

/// Finds robots by the names they announce on the local network.
@MainActor @Observable
final class RobotFinder: NSObject {
    /// `GLOWK` is what an AlphaMini2 announces. The rest are UBTECH's other editions.
    static let types = ["GLOWK", "Mini", "Edu", "Dedu", "Kor"].map { "_\($0)_mini_channel_server._tcp." }

    private(set) var robots: [FoundRobot] = []
    @ObservationIgnored private var browsers: [NetServiceBrowser] = []
    @ObservationIgnored private var services: Set<NetService> = []

    func start() {
        guard browsers.isEmpty else { return }
        browsers = Self.types.map { type in
            let browser = NetServiceBrowser()
            browser.delegate = self
            browser.searchForServices(ofType: type, inDomain: "local.")
            return browser
        }
    }

    func stop() {
        browsers.forEach { $0.stop() }
        services.forEach { $0.stop() }
        browsers = []; services = []; robots = []
    }

    static func serial(_ name: String) -> String {
        name.split(separator: "_", maxSplits: 1).last.map(String.init) ?? name
    }

    static func ipv4(_ addresses: [Data]) -> String? {
        for data in addresses where data.count >= MemoryLayout<sockaddr_in>.size {
            let address = data.withUnsafeBytes { $0.loadUnaligned(as: sockaddr_in.self) }
            guard address.sin_family == sa_family_t(AF_INET) else { continue }
            return String(cString: inet_ntoa(address.sin_addr))
        }
        return nil
    }
}

// NetService calls its delegate on the run loop it was started from, which is the main one here.
extension RobotFinder: NetServiceBrowserDelegate, NetServiceDelegate {
    nonisolated func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        MainActor.assumeIsolated {
            services.insert(service)
            service.delegate = self
            service.resolve(withTimeout: 10)
        }
    }
    nonisolated func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        MainActor.assumeIsolated {
            services.remove(service)
            robots.removeAll { $0.id == Self.serial(service.name) }
        }
    }
    nonisolated func netServiceDidResolveAddress(_ sender: NetService) {
        MainActor.assumeIsolated {
            guard let host = Self.ipv4(sender.addresses ?? []) else { return }
            let robot = FoundRobot(id: Self.serial(sender.name), host: host)
            robots.removeAll { $0.id == robot.id }
            robots.append(robot)
        }
    }
}
