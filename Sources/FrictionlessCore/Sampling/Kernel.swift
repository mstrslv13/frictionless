import Foundation
@preconcurrency import Darwin
import IOKit

typealias FSStat = Darwin.statfs

enum Kernel {
    /// Fetched once. Every call to `mach_host_self()` takes another reference on the port,
    /// so calling it each second (v1) leaks references for as long as the app runs.
    static let host: mach_port_t = mach_host_self()

    static let pageSize: UInt64 = {
        var size: vm_size_t = 0
        return host_page_size(host, &size) == KERN_SUCCESS && size > 0 ? UInt64(size) : 4096
    }()

    /// Seconds since boot, not counting sleep.
    static func uptimeSeconds() -> Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }

    static func integer(_ name: String) -> Int? {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return size == 4 ? Int(Int32(truncatingIfNeeded: value)) : Int(value)
    }

    static func string(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return nil }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }

    static func string<T>(tuple: T) -> String {
        withUnsafeBytes(of: tuple) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    static func bootTime() -> Double? {
        var tv = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &tv, &size, nil, 0) == 0 else { return nil }
        return Double(tv.tv_sec) + Double(tv.tv_usec) / 1e6
    }
}

enum Registry {
    static func forEach(_ className: String, _ body: (io_registry_entry_t) -> Void) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            body(entry)
            IOObjectRelease(entry)
        }
    }

    static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    static func inherited(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntrySearchCFProperty(entry, kIOServicePlane, key as CFString, kCFAllocatorDefault,
                                        IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
    }

    static func id(_ entry: io_registry_entry_t) -> String {
        var id: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(entry, &id)
        return String(id)
    }

    /// Some drivers publish names as strings, others as NUL-terminated data.
    static func text(_ value: Any?) -> String? {
        if let s = value as? String { return s }
        if let d = value as? Data { return String(decoding: d.prefix { $0 != 0 }, as: UTF8.self) }
        return nil
    }

    static func u64(_ value: Any?) -> UInt64? { (value as? NSNumber)?.uint64Value }
}
