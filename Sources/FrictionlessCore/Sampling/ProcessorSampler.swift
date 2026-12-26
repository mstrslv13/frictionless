import Foundation
@preconcurrency import Darwin
import IOKit

struct ProcessorSampler {
    private var previous: [CPUTicks] = []

    mutating func reset() { previous = [] }

    mutating func sample() -> CPUReading? {
        guard let ticks = Self.ticks() else { return nil }
        defer { previous = ticks }
        guard let usage = CPUMath.usage(from: previous, to: ticks) else { return nil }
        var load = [Double](repeating: 0, count: 3)
        getloadavg(&load, 3)
        let counts = Self.taskCounts()
        return CPUReading(user: usage.user, system: usage.system, idle: usage.idle, cores: usage.cores,
                          load1: load[0], load5: load[1], load15: load[2],
                          processes: counts?.tasks, threads: counts?.threads)
    }

    static func ticks() -> [CPUTicks]? {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(Kernel.host, PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS,
              let info else { return nil }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride))
        }
        let stride = Int(CPU_STATE_MAX)
        guard Int(infoCount) >= Int(count) * stride else { return nil }
        return (0..<Int(count)).map { core in
            func tick(_ state: Int32) -> UInt32 { UInt32(bitPattern: info[core * stride + Int(state)]) }
            return CPUTicks(user: tick(CPU_STATE_USER), system: tick(CPU_STATE_SYSTEM),
                            idle: tick(CPU_STATE_IDLE), nice: tick(CPU_STATE_NICE))
        }
    }

    private static let processorSet: processor_set_name_t = {
        var set = processor_set_name_t()
        return processor_set_default(Kernel.host, &set) == KERN_SUCCESS ? set : 0
    }()

    static func taskCounts() -> (tasks: Int, threads: Int)? {
        guard processorSet != 0 else { return nil }
        var info = processor_set_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<processor_set_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                processor_set_statistics(processorSet, PROCESSOR_SET_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS, info.task_count > 0 else { return nil }
        return (Int(info.task_count), Int(info.thread_count))
    }

    static func hostInfo() -> HostInfo {
        let logical = Kernel.integer("hw.logicalcpu") ?? ProcessInfo.processInfo.processorCount
        let version = ProcessInfo.processInfo.operatingSystemVersion
        var os = "\(version.majorVersion).\(version.minorVersion)"
        if version.patchVersion > 0 { os += ".\(version.patchVersion)" }
        return HostInfo(chip: Kernel.string("machdep.cpu.brand_string") ?? "Unknown CPU",
                        model: Kernel.string("hw.model") ?? "Mac",
                        osVersion: os,
                        physicalCores: Kernel.integer("hw.physicalcpu") ?? logical,
                        logicalCores: logical,
                        coreKinds: coreKinds(count: logical),
                        memoryBytes: ProcessInfo.processInfo.physicalMemory)
    }

    /// Cluster letters come from the device tree, so each meter is labelled with the core it measures.
    private static func coreKinds(count: Int) -> [String] {
        let cpus = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard cpus != 0 else { return [] }
        defer { IOObjectRelease(cpus) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(cpus, "IODeviceTree", &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var kinds: [Int: String] = [:]
        while case let cpu = IOIteratorNext(iterator), cpu != 0 {
            defer { IOObjectRelease(cpu) }
            let nameLength = 128
            var name = [CChar](repeating: 0, count: nameLength)
            guard IORegistryEntryGetName(cpu, &name) == KERN_SUCCESS,
                  let index = Int(String(decoding: name.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self).filter(\.isNumber)),
                  let kind = Registry.text(Registry.property(cpu, "cluster-type")), !kind.isEmpty else { continue }
            kinds[index] = kind
        }
        guard kinds.count == count, Set(kinds.values).count > 1 else { return [] }
        return (0..<count).compactMap { kinds[$0] }
    }
}
