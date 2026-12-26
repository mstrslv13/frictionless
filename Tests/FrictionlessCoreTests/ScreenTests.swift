import XCTest
@testable import FrictionlessCore

extension Snapshot {
    static func fixture(time: Double, cpu: Double) -> Snapshot {
        Snapshot(time: time, date: Date(timeIntervalSince1970: 1_800_000_000 + time), interval: 1,
                 host: HostInfo(chip: "Apple M9", model: "Mac99,1", osVersion: "27.0", physicalCores: 4, logicalCores: 4,
                                coreKinds: ["E", "E", "P", "P"], memoryBytes: 16 << 30),
                 uptime: 100_000 + time,
                 cpu: CPUReading(user: cpu, system: 0, idle: 100 - cpu, cores: [cpu, 0, 100, 50], load1: 1, load5: 2, load15: 3, processes: 400, threads: 2000),
                 memory: MemoryReading(total: 16 << 30, app: 6 << 30, wired: 2 << 30, compressed: 1 << 30, cached: 3 << 30, free: 4 << 30,
                                       swapUsed: 0, swapTotal: 0, pressure: .normal, compressionRatio: 2, swapInRate: 0, swapOutRate: 0),
                 gpus: [], disk: DiskReading(readRate: nil, writeRate: nil, readOps: nil, writeOps: nil, sessionRead: 0, sessionWritten: 0, volumes: []),
                 network: NetworkReading(inRate: nil, outRate: nil, sessionIn: 0, sessionOut: 0, primary: nil, router: nil, interfaces: []),
                 power: PowerReading(systemWatts: nil, adapterWatts: nil, battery: nil, thermal: .nominal, lowPowerMode: false))
    }

    /// Everything as large, long or broken as it could get.
    static func hostile(time: Double) -> Snapshot {
        var s = fixture(time: time, cpu: .nan)
        s.uptime = .infinity
        s.host = HostInfo(chip: String(repeating: "Ultra 🚀 ", count: 30), model: "", osVersion: "", physicalCores: 128, logicalCores: 256,
                          coreKinds: (0..<256).map { ["E", "P", "S"][$0 % 3] }, memoryBytes: .max)
        s.cpu = CPUReading(user: .nan, system: .infinity, idle: -5, cores: (0..<256).map { $0 % 5 == 0 ? .nan : Double($0) * 9 },
                           load1: 1e300, load5: .nan, load15: -1, processes: .max, threads: nil)
        s.memory = MemoryReading(total: 0, app: 1 << 60, wired: 1 << 60, compressed: 1 << 60, cached: 1 << 60, free: 1 << 60, swapUsed: .max, swapTotal: 0,
                                 pressure: nil, compressionRatio: .nan, swapInRate: .infinity, swapOutRate: -1)
        s.gpus = (0..<9).map { GPUReading(name: "GPU \($0) " + String(repeating: "x", count: 200), cores: .max, device: .nan, renderer: 1e300, tiler: nil, memoryInUse: .max, memoryAllocated: nil) }
        s.disk = DiskReading(readRate: .infinity, writeRate: 1e300, readOps: .nan, writeOps: 1e300, sessionRead: .max, sessionWritten: .max,
                             volumes: (0..<60).map { VolumeReading(name: "卷 \($0) \u{1b}[31m\n\t" + String(repeating: "n", count: 300), path: $0 == 0 ? "/" : "/Volumes/\($0)", total: $0 % 2 == 0 ? 0 : 1000, free: .max, purgeable: 5, isLocal: true) })
        s.network = NetworkReading(inRate: 1e300, outRate: .nan, sessionIn: .max, sessionOut: .max, primary: "en0", router: String(repeating: "9", count: 99),
                                   interfaces: (0..<40).map { InterfaceReading(id: "en\($0)", label: String(repeating: "L", count: 99), address: $0 % 2 == 0 ? nil : String(repeating: "1", count: 80), inRate: .nan, outRate: 1e300, linkSpeed: .max, isTunnel: false) })
        s.power = PowerReading(systemWatts: .nan, adapterWatts: 1e300, battery: BatteryReading(percent: .nan, isCharging: true, onAC: false, minutesRemaining: .max, cycles: .max, healthPercent: .infinity, celsius: .nan), thermal: .critical, lowPowerMode: true)
        return s
    }
}

final class ScreenTests: XCTestCase {
    private func render(_ page: Page, _ s: Snapshot?, _ h: History = History(), prefs: Prefs = Prefs(), width: Int = 64, height: Int = 28, _ edit: (inout ViewState) -> Void = { _ in }) -> Frame {
        var state = ViewState(); state.page = page; state.timeZone = TimeZone(identifier: "UTC")!; edit(&state)
        return Screen.render(snapshot: s, history: h, prefs: prefs, state: state, width: width, height: height)
    }

    func testEveryPageSurvivesEverySizeAndHostileData() {
        var h = History(capacity: 50)
        for t in 0..<80 { h.append(t % 3 == 0 ? .hostile(time: Double(t)) : .fixture(time: Double(t), cpu: Double(t))) }
        let sizes = [(1, 1), (2, 2), (3, 40), (10, 5), (20, 12), (40, 20), (64, 28), (90, 30), (112, 36), (240, 90), (300, 3)]
        for page in Page.allCases { for (w, height) in sizes { for s in [nil, Snapshot.fixture(time: 90, cpu: 50), .hostile(time: 90)] {
            for cursor in [0, 21, 9999] {
                let f = render(page, s, h, width: w, height: height) { $0.cursor = cursor; $0.toast = cursor == 21 ? "copied" : nil; $0.paused = true; $0.inWindow = cursor == 0 }
                XCTAssertEqual(f.grid.cells.count, w * height)
            }
        } } }
    }

    func testControlCharactersNeverReachTheScreen() {
        for page in Page.allCases {
            let f = render(page, .hostile(time: 1), width: 120, height: 40)
            XCTAssertFalse(f.grid.cells.contains { $0.scalar.value < 32 || $0.scalar.value == 127 }, page.rawValue)
        }
    }

    func testNamesInAnyScriptKeepTheColumnsAligned() {
        var g = Grid(width: 12, height: 4)
        XCTAssertEqual(g.put(0, 0, "Cafe\u{301}"), 4, "decomposed accents take one cell")
        XCTAssertEqual(g[3, 0].scalar, "é")
        XCTAssertEqual(g.put(0, 1, "写真"), 4)
        XCTAssertEqual(g.put(0, 2, "写真写真写真写真", maxWidth: 6), 5, "cut before a character that would straddle the edge")
        XCTAssertEqual(g[4, 2].scalar, "…")
        XCTAssertEqual(g.put(0, 3, "a\u{1b}[31m\u{200d}b"), 6)
    }

    func testBordersAreClosed() {
        for page in Page.allCases { for (w, h) in [(64, 28), (112, 36)] {
            let g = render(page, .fixture(time: 1, cpu: 50), width: w, height: h).grid
            XCTAssertEqual(g[0, 0].scalar, "┌"); XCTAssertEqual(g[w - 1, 0].scalar, "┐")
            XCTAssertEqual(g[0, h - 2].scalar, "└"); XCTAssertEqual(g[w - 1, h - 2].scalar, "┘")
            for y in 1..<(h - 2) {
                XCTAssertTrue(["│", "├"].contains(g[0, y].scalar), "\(page) row \(y): \(g[0, y].scalar)")
                XCTAssertTrue(["│", "┤"].contains(g[w - 1, y].scalar), "\(page) row \(y): \(g[w - 1, y].scalar)")
            }
        } }
    }

    func testMissingSensorsSayNotAvailable() {
        let f = render(.gpu, .fixture(time: 1, cpu: 1))
        XCTAssertTrue(f.grid.text.contains("does not report GPU"))
        XCTAssertTrue(render(.power, .fixture(time: 1, cpu: 1)).grid.text.contains("does not report its power draw"))
        XCTAssertTrue(render(.disk, .fixture(time: 1, cpu: 1)).grid.text.contains("n/a"), "an unknown rate must not read as zero")
        XCTAssertFalse(render(.overview, .fixture(time: 1, cpu: 1)).grid.text.contains(" GPU ─"))
    }

    func testClicksLandOnWhatIsDrawn() {
        let f = render(.settings, .fixture(time: 1, cpu: 1))
        for region in f.regions {
            XCTAssertFalse(region.label.isEmpty)
            XCTAssertTrue(region.rect.x >= 0 && region.rect.x + region.rect.w <= 64 && region.rect.y < 28, region.label)
        }
        let row = f.grid.text.split(separator: "\n", omittingEmptySubsequences: false).firstIndex { $0.contains("] Memory") }!
        XCTAssertEqual(f.action(x: 6, y: row), .adjust(.gauge(.ram), 1))
        XCTAssertEqual(f.action(x: 56, y: row), .move(.ram, -1))
        XCTAssertEqual(f.action(x: 1, y: 27), .go(.overview))
        XCTAssertNil(f.action(x: 63, y: 14))
    }

    func testSettingsCursorIsAlwaysVisible() {
        for i in 0..<SettingID.all(order: Prefs().order).count {
            let f = render(.settings, .fixture(time: 1, cpu: 1)) { $0.cursor = i }
            let highlighted = (3..<26).filter { y in f.grid.row(y).filter { $0.style.contains(.reverse) }.count > 10 }
            XCTAssertEqual(highlighted.count, 1, "row \(i)")
        }
    }

    func testFooterFitsTheSmallestWindow() {
        XCTAssertTrue(render(.overview, nil).grid.text.hasSuffix("? HLP"))
    }

    func testEveryPageSpeaksToVoiceOver() {
        for page in Page.monitors + [.help] {
            let f = render(page, .fixture(time: 1, cpu: 50))
            XCTAssertFalse(f.readouts.isEmpty, page.rawValue)
        }
    }

    func testZeroIsDrawnButMissingDataIsNot() {
        let rows = Braille.area([0, nil, 100, 50], width: 2, height: 1, scale: 100)
        XCTAssertEqual(rows[0][0].value, 0x2840)
        XCTAssertEqual(rows[0][1].value, 0x2800 + 0x47 + 0xA0)
    }
}

/// Reads this Mac's real sensors.
final class LiveSamplerTests: XCTestCase {
    func testReadingsAreInternallyConsistent() async throws {
        let sampler = Sampler()
        let first = await sampler.sample()
        XCTAssertNil(first.cpu, "one reading cannot give a rate")
        XCTAssertNil(first.network.inRate)
        try await Task.sleep(for: .milliseconds(700))
        let s = await sampler.sample()
        let cpu = try XCTUnwrap(s.cpu), m = try XCTUnwrap(s.memory)
        XCTAssertEqual(cpu.user + cpu.system + cpu.idle, 100, accuracy: 0.001)
        XCTAssertEqual(cpu.cores.count, s.host.logicalCores)
        XCTAssertTrue(cpu.cores.allSatisfy { (0...100).contains($0) })
        XCTAssertEqual(s.interval, 0.7, accuracy: 0.3)
        XCTAssertLessThanOrEqual(m.used, m.total)
        // The kernel's page buckets must add up to the RAM that is fitted, bar what firmware reserves.
        XCTAssertEqual(Double(m.app + m.wired + m.compressed + m.cached + m.free) / Double(m.total), 1, accuracy: 0.04)
        XCTAssertNotNil(s.disk.boot)
        await sampler.rebase()
        let afterWake = await sampler.sample()
        XCTAssertNil(afterWake.cpu); XCTAssertNil(afterWake.disk.readRate); XCTAssertNil(afterWake.network.inRate)
    }

    func testNetworkCountersAre64Bit() throws {
        // getifaddrs reports the same counter cut to 32 bits, which is what v1 displayed.
        var list: UnsafeMutablePointer<ifaddrs>?
        XCTAssertEqual(getifaddrs(&list), 0)
        defer { freeifaddrs(list) }
        var checked = 0, cursor = list
        while let i = cursor {
            defer { cursor = i.pointee.ifa_next }
            let name = String(cString: i.pointee.ifa_name)
            guard i.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK), NetworkSampler.isPhysical(name),
                  let data = i.pointee.ifa_data?.assumingMemoryBound(to: if_data.self), let full = NetworkSampler.counters(name) else { continue }
            let low = UInt32(truncatingIfNeeded: full.received)
            XCTAssertLessThan(low &- data.pointee.ifi_ibytes &+ 2048, 50_000_000, name)
            checked += 1
        }
        try XCTSkipIf(checked == 0, "no physical network ports")
    }
}
