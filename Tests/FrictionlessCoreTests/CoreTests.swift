import XCTest
@testable import FrictionlessCore

final class CounterTests: XCTestCase {
    func testCPUTicksSurviveThe32BitWrap() throws {
        // v1 crashed here: plain UInt32 subtraction traps once a counter wraps on a long uptime.
        let old = [CPUTicks(user: .max - 9, system: 100, idle: .max - 49, nice: 0)]
        let new = [CPUTicks(user: 15, system: 125, idle: 0, nice: 0)]
        let r = try XCTUnwrap(CPUMath.usage(from: old, to: new))
        XCTAssertEqual(r.user, 25, accuracy: 1e-9)
        XCTAssertEqual(r.system, 25, accuracy: 1e-9)
        XCTAssertEqual(r.idle, 50, accuracy: 1e-9)
    }

    func testCPUUsageNeedsTwoMatchingReadings() {
        let t = [CPUTicks(user: 1, system: 1, idle: 1, nice: 1)]
        XCTAssertNil(CPUMath.usage(from: [], to: t))
        XCTAssertNil(CPUMath.usage(from: t, to: t + t), "core count changed")
        XCTAssertNil(CPUMath.usage(from: t, to: t), "no time passed")
    }

    func testCountersIgnoreNewVanishedAndResetSources() {
        var c = CounterSet()
        XCTAssertEqual(c.deltas(["en0": 5_000_000_000]), ["en0": 0], "a first sighting is not traffic")
        XCTAssertEqual(c.deltas(["en0": 5_000_000_100, "en5": 900]), ["en0": 100, "en5": 0])
        XCTAssertEqual(c.deltas(["en5": 950]), ["en5": 50], "a vanished port must not go negative")
        XCTAssertEqual(c.deltas(["en5": 3, "en0": 7]), ["en5": 0, "en0": 0], "reset and returning ports start over")
    }

    func testNetworkPortsAreClassified() {
        for n in ["en0", "en12", "pdp_ip0"] { XCTAssertTrue(NetworkSampler.isPhysical(n)); XCTAssertFalse(NetworkSampler.isTunnel(n)) }
        for n in ["utun3", "ipsec0", "ppp0"] { XCTAssertTrue(NetworkSampler.isTunnel(n)); XCTAssertFalse(NetworkSampler.isPhysical(n)) }
        for n in ["lo0", "bridge0", "awdl0", "llw0", "ap1", "gif0"] { XCTAssertFalse(NetworkSampler.isPhysical(n) || NetworkSampler.isTunnel(n), n) }
    }

    func testPowerTelemetryRejectsNonsense() {
        XCTAssertEqual(PowerSampler.milliwatts(NSNumber(value: 48_007)), 48.007)
        XCTAssertNil(PowerSampler.milliwatts(NSNumber(value: 0)))
        XCTAssertNil(PowerSampler.milliwatts(NSNumber(value: UInt64.max - 200)), "a negative reading stored unsigned")
        XCTAssertNil(PowerSampler.milliwatts(nil))
    }
}

final class FormatTests: XCTestCase {
    func testUnitsNeverShowFourDigits() {
        XCTAssertEqual(Fmt.bytes(0), "0 B")
        XCTAssertEqual(Fmt.bytes(999), "999 B")
        XCTAssertEqual(Fmt.bytes(1000), "1.00 KB")
        XCTAssertEqual(Fmt.bytes(999_499), "999 KB")
        XCTAssertEqual(Fmt.bytes(999_600), "1.00 MB")
        XCTAssertEqual(Fmt.memory(1_073_741_824), "1.00 GB")
        XCTAssertEqual(Fmt.memory(1010 * 1_048_576), "0.99 GB")
        XCTAssertEqual(Fmt.memory(34_359_738_368), "32.0 GB")
        var v: UInt64 = 1
        while v < 1 << 46 { for f in [Fmt.bytes(v), Fmt.memory(v), Fmt.rate(Double(v)), Fmt.rate(Double(v), bits: true)] { XCTAssertLessThanOrEqual(f.split(separator: " ")[0].count, 4, f) }; v = v &* 3 / 2 + 1 }
    }

    func testRates() {
        XCTAssertEqual(Fmt.rate(nil), "n/a")
        XCTAssertEqual(Fmt.rate(1_250_000), "1.25 MB/s")
        XCTAssertEqual(Fmt.rate(1_250_000, bits: true), "10.0 Mb/s")
        XCTAssertEqual(Fmt.axisRate(5_000_000), "5 MB/s")
        XCTAssertEqual(Fmt.axisRate(2_500_000), "2.5 MB/s")
        XCTAssertEqual(Fmt.linkSpeed(2_500_000_000), "2.5 Gb/s")
        XCTAssertEqual(Fmt.linkSpeed(10_000_000_000), "10 Gb/s")
    }

    func testOddNumbersDoNotCrash() {
        for v in [Double.nan, .infinity, -.infinity, -1, 1e300] {
            _ = Fmt.percent(v); _ = Fmt.rate(v); _ = Fmt.uptime(v); _ = Fmt.watts(v); _ = Fmt.niceCeiling(v, floor: 1); _ = Fmt.axisRate(v)
        }
        XCTAssertEqual(Fmt.percent(104), "100.0%")
        XCTAssertEqual(Fmt.decimal(-0.0001, 1), "0.0")
    }

    func testNiceCeiling() {
        XCTAssertEqual(Fmt.niceCeiling(3, floor: 1), 5)
        XCTAssertEqual(Fmt.niceCeiling(20, floor: 1), 20)
        XCTAssertEqual(Fmt.niceCeiling(5_100_000, floor: 1), 10_000_000)
        XCTAssertEqual(Fmt.niceCeiling(0, floor: 1_000_000), 1_000_000)
    }

    func testUptime() {
        XCTAssertEqual(Fmt.uptime(3 * 86400 + 4 * 3600 + 12 * 60), "3d 04:12")
        XCTAssertEqual(Fmt.uptime(59), "00:00")
    }
}

final class HistoryTests: XCTestCase {
    private func history(_ samples: [(Double, Double)], capacity: Int = 7200) -> History {
        var h = History(capacity: capacity)
        for (t, v) in samples { h.append(.fixture(time: t, cpu: v)) }
        return h
    }

    func testRingKeepsOnlyTheNewest() {
        let h = history((0..<25).map { (Double($0), Double($0)) }, capacity: 10)
        XCTAssertEqual(h.count, 10)
        XCTAssertEqual(h.stats(.cpu, window: 1000), SeriesStats(min: 15, mean: 19.5, max: 24))
    }

    func testStatsCoverOnlyTheWindow() {
        let h = history((0..<100).map { (Double($0), $0 < 90 ? 99 : 10) })
        XCTAssertEqual(h.stats(.cpu, window: 9)?.max, 10)
        XCTAssertNil(History().stats(.cpu, window: 60))
    }

    func testBucketsAverage() {
        let h = history([(100.1, 10), (100.6, 30), (101.2, 50)])
        XCTAssertEqual(h.buckets(.cpu, columns: 2, window: 2, sampleInterval: 0.5), [20, 50])
    }

    func testSleepLeavesAGap() {
        let h = history([(10, 5), (11, 5), (12, 5), (30, 9), (31, 9)])
        let b = h.buckets(.cpu, columns: 22, window: 22, sampleInterval: 1)
        XCTAssertEqual(b.last, 9)
        XCTAssertTrue(b[4..<19].allSatisfy { $0 == nil }, "\(b)")
    }

    func testNoHolesWhenColumnsAreNarrowerThanTheInterval() {
        let h = history((0..<200).map { (1000 + Double($0) * 1.003, 42) })
        for columns in [60, 72, 110, 160] {
            let b = h.buckets(.cpu, columns: columns, window: 60, sampleInterval: 1)
            XCTAssertFalse(b.contains { $0 == nil }, "\(columns) columns: \(b)")
        }
    }

    func testFasterSamplingLeavesOldGraphsWhole() {
        var h = History()
        for t in stride(from: 0.0, through: 40, by: 5) { var s = Snapshot.fixture(time: t, cpu: 42); s.interval = 5; h.append(s) }
        for t in stride(from: 40.5, through: 45, by: 0.5) { var s = Snapshot.fixture(time: t, cpu: 42); s.interval = 0.5; h.append(s) }
        XCTAssertFalse(h.buckets(.cpu, columns: 80, window: 40, sampleInterval: 0.5).contains { $0 == nil })
    }

    func testAbsurdVolumeSizesDoNotTrap() {
        XCTAssertNil(VolumeSampler.bytes(.max, 4096))
        XCTAssertEqual(VolumeSampler.bytes(10, 4096), 40960)
    }

    func testOldColumnsKeepTheirHeightAsTimePasses() {
        var h = history((0..<600).map { (Double($0), Double($0 * 7919 % 100)) })
        let before = h.buckets(.cpu, columns: 60, window: 300, sampleInterval: 1)
        for t in 600..<605 { h.append(.fixture(time: Double(t), cpu: 1)) }
        let after = h.buckets(.cpu, columns: 60, window: 300, sampleInterval: 1)
        XCTAssertEqual(Array(before[1..<60]), Array(after[0..<59]))
    }

    func testClockGoingBackwardsIsIgnored() {
        XCTAssertEqual(history([(10, 1), (9, 2), (10, 3), (11, 4)]).count, 2)
    }

    func testCSV() {
        let lines = history([(1, 12.3456), (2, 50)]).csv(window: 60).split(separator: "\n")
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(lines[0].split(separator: ",").count, Metric.allCases.count + 1)
        XCTAssertTrue(lines[1].contains(",12.346,"))
        XCTAssertEqual(lines[1].filter { $0 == "," }.count, Metric.allCases.count, "missing values stay as empty columns")
    }
}

final class PrefsTests: XCTestCase {
    func testRoundTrip() {
        var p = Prefs()
        for item in SettingID.all(order: p.order) { p.adjust(item, by: 1) }
        p.move(.net, by: -2); p.cycleWindow()
        XCTAssertNotEqual(p, Prefs())
        XCTAssertEqual(Prefs(stored: p.stored), p)
    }

    func testMigratesVersion1Settings() {
        let p = Prefs(stored: ["isSingleIconMode": false, "showDisk": false, "menuOrderString": "net,cpu,ram,disk",
                               "rotationInterval": 7.0, "ramDisplayMode": "Used", "diskDisplayMode": "Free"])
        XCTAssertEqual(p.layout, .split)
        XCTAssertEqual(p.visible, [.net, .cpu, .ram])
        XCTAssertEqual(p.order, [.net, .cpu, .ram, .disk, .gpu, .power])
        XCTAssertEqual(p.rotationSeconds, 5)
        XCTAssertEqual(p.memoryAmount, .used)
        XCTAssertEqual(p.diskAmount, .free)
        XCTAssertFalse(p.alerts)
    }

    func testDamagedSettingsFallBackToDefaults() {
        let p = Prefs(stored: ["v2": true, "layout": "spiral", "order": ["cpu", "cpu", "warp"], "sampleInterval": 0.0,
                               "textSize": -4, "rotationSeconds": "x", "windowMinutes": 9999, "cpuAlert": 0])
        XCTAssertEqual(p, Prefs(), "a zero interval would spin the CPU")
        XCTAssertEqual(Set(p.order).count, Gauge.allCases.count)
    }

    func testEverySettingCyclesBackToTheStart() {
        for item in SettingID.all(order: Prefs().order) {
            var p = Prefs()
            var steps = 0
            repeat { p.adjust(item, by: 1); steps += 1 } while p != Prefs() && steps < 50
            XCTAssertLessThan(steps, 50, "\(item)")
            p.adjust(item, by: 1); p.adjust(item, by: -1)
            XCTAssertEqual(p, Prefs(), "\(item) is not reversible")
        }
    }
}

final class AlertTests: XCTestCase {
    private var prefs: Prefs { var p = Prefs(); p.alerts = true; return p }

    func testFiresOnceAfterTheHoldTime() {
        var e = AlertEngine()
        var fired: [Double] = []
        for t in 0..<300 where !e.evaluate(.fixture(time: Double(t), cpu: 97), prefs: prefs).isEmpty { fired.append(Double(t)) }
        XCTAssertEqual(fired, [60])
    }

    func testBriefSpikesAreIgnored() {
        var e = AlertEngine()
        for t in 0..<600 { XCTAssertTrue(e.evaluate(.fixture(time: Double(t), cpu: t % 50 == 0 ? 10 : 99), prefs: prefs).isEmpty) }
    }

    func testRearmsOnlyAfterClearingAndCoolingDown() {
        var e = AlertEngine()
        var fired: [Int] = []
        for t in 0..<3000 {
            let cpu: Double = (100..<130).contains(t) || (1200..<1230).contains(t) ? 20 : 99
            if !e.evaluate(.fixture(time: Double(t), cpu: cpu), prefs: prefs).isEmpty { fired.append(t) }
        }
        XCTAssertEqual(fired, [60, 960, 1860], "each repeat waits out the cooldown")
    }

    func testOffMeansOff() {
        var e = AlertEngine()
        for t in 0..<300 { XCTAssertTrue(e.evaluate(.fixture(time: Double(t), cpu: 100), prefs: Prefs()).isEmpty) }
    }

    func testDiskAlertUsesFinderAvailableSpace() {
        var e = AlertEngine()
        var s = Snapshot.fixture(time: 0, cpu: 1)
        s.disk.volumes = [VolumeReading(name: "Mac", path: "/", total: 1000, free: 30, purgeable: 400, isLocal: true)]
        for t in 0..<100 { s.time = Double(t); XCTAssertTrue(e.evaluate(s, prefs: prefs).isEmpty) }
        s.disk.volumes[0].purgeable = 0
        var kinds: [Alert.Kind] = []
        for t in 100..<200 { s.time = Double(t); kinds += e.evaluate(s, prefs: prefs).map(\.kind) }
        XCTAssertEqual(kinds, [.disk])
    }
}
