import Foundation
@preconcurrency import Darwin

struct MemorySampler {
    private var previousSwap: (ins: UInt64, outs: UInt64)?

    mutating func reset() { previousSwap = nil }

    mutating func sample(elapsed: Double) -> MemoryReading? {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(Kernel.host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let page = Kernel.pageSize
        let internalPages = UInt64(vm.internal_page_count), purgeable = UInt64(vm.purgeable_count)
        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        let hasSwap = sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0

        var inRate = 0.0, outRate = 0.0
        if let previousSwap, elapsed > 0 {
            inRate = Double((vm.swapins >= previousSwap.ins ? vm.swapins - previousSwap.ins : 0) * page) / elapsed
            outRate = Double((vm.swapouts >= previousSwap.outs ? vm.swapouts - previousSwap.outs : 0) * page) / elapsed
        }
        previousSwap = (vm.swapins, vm.swapouts)

        return MemoryReading(
            total: ProcessInfo.processInfo.physicalMemory,
            app: (internalPages > purgeable ? internalPages - purgeable : 0) * page,
            wired: UInt64(vm.wire_count) * page,
            compressed: UInt64(vm.compressor_page_count) * page,
            cached: (UInt64(vm.external_page_count) + purgeable) * page,
            // free_count includes speculative (read-ahead) pages, which hold file data and are already in `cached`.
            free: UInt64(vm.free_count > vm.speculative_count ? vm.free_count - vm.speculative_count : 0) * page,
            swapUsed: hasSwap ? swap.xsu_used : 0,
            swapTotal: hasSwap ? swap.xsu_total : 0,
            pressure: Kernel.integer("kern.memorystatus_vm_pressure_level").flatMap(PressureLevel.init(rawValue:)),
            compressionRatio: vm.compressor_page_count > 0
                ? Double(vm.total_uncompressed_pages_in_compressor) / Double(vm.compressor_page_count) : nil,
            swapInRate: inRate, swapOutRate: outRate)
    }
}
