import Foundation
import IOKit
import IOKit.ps

struct PowerSampler {
    /// The last good telemetry. Busy Macs skip a refresh now and then, reporting zeros for a minute.
    private var held: (system: Double, adapter: Double?, at: Double)?

    mutating func sample() -> PowerReading {
        let now = Date().timeIntervalSince1970
        var fresh = false
        var cycles: Int?, health: Double?, celsius: Double?
        Registry.forEach("AppleSmartBattery") { entry in
            if let telemetry = Registry.property(entry, "PowerTelemetryData") as? [String: Any],
               let watts = Self.milliwatts(telemetry["SystemLoad"]) {
                let at = (Registry.property(entry, "UpdateTime") as? NSNumber)?.doubleValue ?? now
                held = (watts, Self.milliwatts(telemetry["SystemPowerIn"]), min(at, now))
                fresh = true
            }
            guard (Registry.property(entry, "BatteryInstalled") as? NSNumber)?.boolValue == true else { return }
            cycles = (Registry.property(entry, "CycleCount") as? NSNumber)?.intValue
            if let design = (Registry.property(entry, "DesignCapacity") as? NSNumber)?.doubleValue, design > 0,
               let now = ((Registry.property(entry, "NominalChargeCapacity") ?? Registry.property(entry, "AppleRawMaxCapacity")) as? NSNumber)?.doubleValue {
                health = min(now / design * 100, 100)
            }
            // Reported in hundredths of a degree Celsius.
            celsius = (Registry.property(entry, "Temperature") as? NSNumber).map { $0.doubleValue / 100 }
        }

        if !fresh, let last = held, !(0...Self.longestHold).contains(now - last.at) { held = nil }
        let info = ProcessInfo.processInfo
        return PowerReading(systemWatts: held?.system, adapterWatts: held?.adapter, age: held.map { now - $0.at },
                            battery: battery(cycles: cycles, health: health, celsius: celsius),
                            thermal: ThermalLevel(rawValue: info.thermalState.rawValue) ?? .nominal,
                            lowPowerMode: info.isLowPowerModeEnabled)
    }

    /// Refreshes come about a minute apart, so this rides out two missed ones. The screen shows the reading's age.
    static let longestHold = 200.0

    /// Telemetry is an unsigned count of milliwatts. Values no Mac can draw mean "not reported".
    static func milliwatts(_ value: Any?) -> Double? {
        guard let raw = (value as? NSNumber)?.doubleValue, raw > 0, raw < 2_000_000 else { return nil }
        return raw / 1000
    }

    private func battery(cycles: Int?, health: Double?, celsius: Double?) -> BatteryReading? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let d = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = (d[kIOPSCurrentCapacityKey] as? NSNumber)?.doubleValue,
                  let maximum = (d[kIOPSMaxCapacityKey] as? NSNumber)?.doubleValue, maximum > 0 else { continue }
            let charging = (d[kIOPSIsChargingKey] as? NSNumber)?.boolValue ?? false
            let minutes = (d[charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey] as? NSNumber)?.intValue
            return BatteryReading(percent: current / maximum * 100, isCharging: charging,
                                  onAC: d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue,
                                  minutesRemaining: minutes.flatMap { $0 > 0 ? $0 : nil },
                                  cycles: cycles, healthPercent: health, celsius: celsius)
        }
        return nil
    }
}
