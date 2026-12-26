import Foundation
@preconcurrency import Darwin
import IOKit
import SystemConfiguration

struct NetworkSampler {
    private var received = CounterSet(), sent = CounterSet()
    private var hasBaseline = false
    private var sessionIn: UInt64 = 0, sessionOut: UInt64 = 0
    private var labels: [String: String] = [:]
    private var speeds: [String: (value: UInt64?, at: Double)] = [:]
    private let store = SCDynamicStoreCreate(nil, "FrictionlessMonitor" as CFString, nil, nil)

    mutating func reset() { received.reset(); sent.reset(); hasBaseline = false }

    /// Physical ports only. Bridges, AirDrop links and VPN tunnels carry traffic that is
    /// also counted on a physical port, so v1's "sum everything" overstated the totals.
    static func isPhysical(_ name: String) -> Bool { name.hasPrefix("en") || name.hasPrefix("pdp_ip") }
    /// `ppp` is an L2TP VPN or PPPoE. Both run over a port that is already counted.
    static func isTunnel(_ name: String) -> Bool { ["utun", "ipsec", "ppp", "tun", "tap", "wg"].contains { name.hasPrefix($0) } }

    mutating func sample(elapsed: Double, now: Double) -> NetworkReading {
        var addresses: [String: String] = [:], addresses6: [String: String] = [:]
        var names: [String] = []
        var list: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&list) == 0 {
            defer { freeifaddrs(list) }
            var cursor = list
            while let item = cursor {
                defer { cursor = item.pointee.ifa_next }
                guard item.pointee.ifa_flags & UInt32(IFF_UP) != 0, let address = item.pointee.ifa_addr else { continue }
                let name = String(cString: item.pointee.ifa_name)
                switch Int32(address.pointee.sa_family) {
                case AF_LINK: names.append(name)
                case AF_INET: if addresses[name] == nil, let text = Self.text(address), !text.hasPrefix("169.254.") { addresses[name] = text } // Self-assigned: no real address.
                case AF_INET6: if addresses6[name] == nil, let text = Self.text(address), !text.hasPrefix("fe80") { addresses6[name] = text }
                default: break
                }
            }
        }

        // Some networks hand out IPv6 only.
        addresses.merge(addresses6) { v4, _ in v4 }

        var ins: [String: UInt64] = [:], outs: [String: UInt64] = [:]
        // macOS keeps several idle tunnels open for its own services; only addressed ones are real VPNs.
        for name in names where Self.isPhysical(name) || (Self.isTunnel(name) && addresses[name] != nil) {
            guard let data = Self.counters(name) else { continue }
            ins[name] = data.received; outs[name] = data.sent
        }
        let dIn = received.deltas(ins), dOut = sent.deltas(outs)
        let valid = hasBaseline && elapsed > 0
        hasBaseline = true

        if labels.isEmpty { labels = Self.displayNames() }
        let primary = primaryService()
        var totalIn: UInt64 = 0, totalOut: UInt64 = 0
        var interfaces: [InterfaceReading] = []
        for name in ins.keys {
            let tunnel = Self.isTunnel(name)
            if !tunnel { totalIn += dIn[name] ?? 0; totalOut += dOut[name] ?? 0 }
            // List a port once it has an address; quiet, unconfigured ports are noise.
            guard let address = addresses[name] else { continue }
            interfaces.append(InterfaceReading(
                id: name, label: tunnel ? "VPN" : labels[name] ?? "Network", address: address,
                inRate: valid ? Double(dIn[name] ?? 0) / elapsed : 0, outRate: valid ? Double(dOut[name] ?? 0) / elapsed : 0,
                linkSpeed: tunnel ? nil : linkSpeed(name, now: now), isTunnel: tunnel))
        }
        if valid { sessionIn += totalIn; sessionOut += totalOut }
        interfaces.sort { a, b in
            (a.id == primary.interface ? 0 : a.isTunnel ? 2 : 1, a.id) < (b.id == primary.interface ? 0 : b.isTunnel ? 2 : 1, b.id)
        }
        return NetworkReading(inRate: valid ? Double(totalIn) / elapsed : nil, outRate: valid ? Double(totalOut) / elapsed : nil,
                              sessionIn: sessionIn, sessionOut: sessionOut,
                              primary: primary.interface, router: primary.router, interfaces: interfaces)
    }

    private static func text(_ address: UnsafeMutablePointer<sockaddr>) -> String? {
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { return nil }
        return String(decoding: host.prefix { $0 != 0 && $0 != 37 /* % scope */ }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }

    /// Byte counters from the interface MIB. The usual sources (`getifaddrs`, `NET_RT_IFLIST2`)
    /// hand apps values cut to 32 bits, and the latter also rounds to whole kilobytes.
    static func counters(_ name: String) -> (received: UInt64, sent: UInt64)? {
        let index = if_nametoindex(name)
        guard index != 0 else { return nil }
        var mib: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, Int32(index), IFDATA_GENERAL]
        var data = ifmibdata()
        var size = MemoryLayout<ifmibdata>.size
        guard sysctl(&mib, UInt32(mib.count), &data, &size, nil, 0) == 0 else { return nil }
        return (data.ifmd_data.ifi_ibytes, data.ifmd_data.ifi_obytes)
    }

    private func primaryService() -> (interface: String?, router: String?) {
        guard let store else { return (nil, nil) }
        for key in ["State:/Network/Global/IPv4", "State:/Network/Global/IPv6"] {
            if let info = SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any],
               let interface = info["PrimaryInterface"] as? String {
                return (interface, info["Router"] as? String)
            }
        }
        return (nil, nil)
    }

    private static func displayNames() -> [String: String] {
        var result: [String: String] = [:]
        for interface in (SCNetworkInterfaceCopyAll() as? [SCNetworkInterface]) ?? [] {
            if let id = SCNetworkInterfaceGetBSDName(interface) as String?,
               let name = SCNetworkInterfaceGetLocalizedDisplayName(interface) as String? { result[id] = name }
        }
        return result
    }

    private mutating func linkSpeed(_ name: String, now: Double) -> UInt64? {
        if let cached = speeds[name], now - cached.at < 15 { return cached.value }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault, 0, name))
        var value: UInt64?
        if service != 0 {
            value = Registry.u64(Registry.inherited(service, "IOLinkSpeed")).flatMap { $0 > 0 ? $0 : nil }
            IOObjectRelease(service)
        }
        speeds[name] = (value, now)
        return value
    }
}
