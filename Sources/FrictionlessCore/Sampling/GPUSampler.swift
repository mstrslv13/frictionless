import Foundation
import IOKit

struct GPUSampler {
    func sample() -> [GPUReading] {
        var result: [GPUReading] = []
        Registry.forEach("IOAccelerator") { entry in
            guard let stats = Registry.property(entry, "PerformanceStatistics") as? [String: Any] else { return }
            func percent(_ keys: String...) -> Double? {
                for key in keys { if let n = stats[key] as? NSNumber { return min(max(n.doubleValue, 0), 100) } }
                return nil
            }
            guard let device = percent("Device Utilization %", "GPU Activity(%)", "Renderer Utilization %") else { return }
            result.append(GPUReading(
                name: Registry.text(Registry.property(entry, "model")) ?? Registry.text(Registry.inherited(entry, "model")) ?? "GPU",
                cores: (Registry.property(entry, "gpu-core-count") as? NSNumber)?.intValue,
                device: device,
                renderer: percent("Renderer Utilization %"),
                tiler: percent("Tiler Utilization %"),
                memoryInUse: Registry.u64(stats["In use system memory"]) ?? Registry.u64(stats["vramUsedBytes"]),
                memoryAllocated: Registry.u64(stats["Alloc system memory"])))
        }
        return result
    }
}
