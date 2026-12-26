import Foundation

public struct ViewState: Sendable, Equatable {
    public var page: Page = .overview
    /// Highlighted row on the settings page.
    public var cursor = 0
    public var paused = false
    public var inWindow = false
    public var toast: String?
    public var launchAtLogin = "off"
    public var alertsBlocked = false
    public var version = ""
    public var timeZone: TimeZone = .current
    public init() {}
}

/// Draws a whole screen from plain values. No clocks, no globals: the same input always
/// gives the same cells, which is what makes the interface testable as text.
public struct Screen {
    public static let minimumWidth = 64, minimumHeight = 28

    let snapshot: Snapshot?
    let history: History
    let prefs: Prefs
    let state: ViewState
    var frame: Frame

    public static func render(snapshot: Snapshot?, history: History, prefs: Prefs, state: ViewState,
                              width: Int, height: Int) -> Frame {
        var screen = Screen(snapshot: snapshot, history: history, prefs: prefs, state: state,
                            frame: Frame(width: width, height: height))
        screen.draw()
        return screen.frame
    }

    private var width: Int { frame.grid.width }
    private var height: Int { frame.grid.height }
    private var window: Double { Double(prefs.windowMinutes) * 60 }
    private var spanLabel: String { prefs.windowMinutes == 60 ? "1h" : "\(prefs.windowMinutes)m" }

    private mutating func draw() {
        let body = Rect(0, 2, width, height - 3)
        frame.grid.box(Rect(0, 0, width, height - 1))
        header()
        footer()
        guard let s = snapshot else {
            frame.grid.hline(0, 2, width)
            frame.grid.put(2, 4, state.page == .settings || state.page == .help ? "" : "reading sensors ...")
            if state.page == .settings { settings(body) } else if state.page == .help { help(body) }
            return
        }
        switch state.page {
        case .overview: overview(body, s)
        case .cpu: cpu(body, s)
        case .gpu: gpu(body, s)
        case .memory: memory(body, s)
        case .disk: disk(body, s)
        case .network: network(body, s)
        case .power: power(body, s)
        case .settings: settings(body)
        case .help: help(body)
        }
    }

    // MARK: Chrome

    private mutating func header() {
        frame.grid.put(2, 0, " FRICTIONLESS ", .bold)
        var right = width - 2
        func button(_ text: String, _ action: Action, _ label: String) {
            right -= text.count
            frame.grid.put(right, 0, text, .bold)
            frame.regions.append(Region(rect: Rect(right, 0, text.count, 1), action: action, label: label, role: .button))
            right -= 1
        }
        if state.inWindow { button("[x]", .close, "Close window") } else { button("[+]", .openWindow, "Open in a window") }
        button("[\(spanLabel)]", .span(1), "Graph time span, \(prefs.windowMinutes) minutes")
        if state.paused { button("[PAUSED]", .pause, "Resume") }
        if let s = snapshot {
            right -= 10
            frame.grid.put(right, 0, " \(Fmt.clock(s.date, timeZone: state.timeZone)) ")
        }

        if let toast = state.toast {
            frame.grid.put(1, 1, " " + toast.padding(toLength: max(width - 3, 0), withPad: " ", startingAt: 0), .reverse, maxWidth: width - 2)
            frame.say(Rect(1, 1, width - 2, 1), toast)
        } else if let s = snapshot {
            let up = "up \(Fmt.uptime(s.uptime))"
            let host = [s.host.chip, s.host.coreSummary, Fmt.memory(s.host.memoryBytes).replacingOccurrences(of: ".0 ", with: " "),
                        "macOS \(s.host.osVersion)"].joined(separator: "  ")
            frame.grid.put(2, 1, host, maxWidth: width - 5 - up.count)
            frame.grid.putRight(width - 2, 1, up)
            frame.say(Rect(1, 1, width - 2, 1), "\(host), \(up)")
        }
    }

    private mutating func footer() {
        let y = height - 1
        var x = 1
        let roomy = width >= 84
        func item(_ key: String, _ name: String, _ page: Page) {
            let selected = state.page == page
            let text = "\(key) \(name)"
            let cells = text.count + 2
            frame.grid.put(x, y, " \(text) ", selected ? [.reverse, .bold] : [])
            if !selected { frame.grid.put(x + 1, y, key, .bold) }
            frame.regions.append(Region(rect: Rect(x, y, cells, 1), action: .go(page), label: page.name, role: .tab(selected: selected)))
            x += cells
        }
        for (i, page) in Page.monitors.enumerated() {
            item("\(i + 1)", page == .overview ? "ALL" : Gauge.allCases.first { $0.page == page }!.label, page)
        }
        x += roomy ? 2 : 0
        if roomy { item("s", "SETUP", .settings); item("?", "HELP", .help) } else { item("s", "SET", .settings); item("?", "HLP", .help) }
    }

    // MARK: Graph helpers

    private func series(_ metric: Metric, cells: Int) -> [Double?] {
        history.buckets(metric, columns: cells * 2, window: window, sampleInterval: prefs.sampleInterval)
    }

    private func rate(_ v: Double?) -> String { Fmt.rate(v, bits: prefs.networkBits) }

    /// A full-width graph with its scale on the left and its time span underneath.
    private mutating func chart(_ r: Rect, _ metric: Metric, scale: Double, detail: ((Double) -> String)? = nil, label: @escaping (Double) -> String) {
        let exact = detail ?? label
        let top = label(scale), middle = label(scale / 2), bottom = label(0)
        let gutter = max(top.count, middle.count, bottom.count) + 1
        let plot = Rect(r.x + gutter + 1, r.y, r.w - gutter - 1, r.h - 1)
        guard plot.w > 4, plot.h > 0 else { return }
        frame.grid.putRight(r.x + gutter - 1, plot.y, top)
        if plot.h >= 5 { frame.grid.putRight(r.x + gutter - 1, plot.y + plot.h / 2, middle) }
        if plot.h >= 2 { frame.grid.putRight(r.x + gutter - 1, plot.y + plot.h - 1, bottom) }
        frame.grid.vline(plot.x - 1, plot.y, plot.h)
        frame.area(plot, series(metric, cells: plot.w), scale: scale)
        let y = plot.y + plot.h
        frame.grid.put(plot.x, y, "-\(spanLabel)")
        frame.grid.putRight(plot.x + plot.w, y, "now")
        if let stats = history.stats(metric, window: window) {
            let text = "min \(exact(stats.min))   avg \(exact(stats.mean))   max \(exact(stats.max))"
            let x = plot.x + (plot.w - text.count) / 2
            if text.count + 14 < plot.w {
                frame.grid.put(x, y, text)
                frame.say(Rect(r.x, r.y, r.w, r.h), "Last \(prefs.windowMinutes) minutes: minimum \(exact(stats.min)), average \(exact(stats.mean)), maximum \(exact(stats.max))")
            }
        }
    }

    private func rateScale(_ metrics: Metric..., floor: Double) -> Double {
        let peak = metrics.compactMap { history.stats($0, window: window)?.max }.max() ?? 0
        // Pick round numbers in the unit being shown.
        return prefs.networkBits && metrics.contains(where: { $0 == .netIn || $0 == .netOut })
            ? Fmt.niceCeiling(peak * 8, floor: floor * 8) / 8 : Fmt.niceCeiling(peak, floor: floor)
    }

    // MARK: Overview

    private struct Tile {
        var title: String, value: String, page: Page
        var graphs: [(metric: Metric, scale: Double, label: String)]
        var pairs: [(String, String)]
    }

    private func tile(_ gauge: Gauge, _ s: Snapshot) -> Tile? {
        switch gauge {
        case .cpu:
            var pairs = [("user", Fmt.percent(s.cpu?.user)), ("system", Fmt.percent(s.cpu?.system)),
                         ("load", s.cpu.map { Fmt.decimal($0.load1, 2) } ?? "n/a"), ("load 5m", s.cpu.map { Fmt.decimal($0.load5, 2) } ?? "n/a"),
                         ("load 15m", s.cpu.map { Fmt.decimal($0.load15, 2) } ?? "n/a")]
            if let p = s.cpu?.processes { pairs.append(("processes", "\(p)")) }
            if let t = s.cpu?.threads { pairs.append(("threads", "\(t)")) }
            return Tile(title: "CPU", value: Fmt.percent(s.cpu?.total), page: .cpu, graphs: [(.cpu, 100, "")], pairs: pairs)
        case .gpu:
            guard let g = s.gpus.max(by: { $0.device < $1.device }) else { return nil }
            var pairs: [(String, String)] = []
            if let v = g.renderer { pairs.append(("renderer", Fmt.percent(v, places: 0))) }
            if let v = g.tiler { pairs.append(("tiler", Fmt.percent(v, places: 0))) }
            if let v = g.memoryInUse { pairs.append(("memory", Fmt.memory(v))) }
            if let v = g.memoryAllocated { pairs.append(("allocated", Fmt.memory(v))) }
            if let v = g.cores { pairs.append(("cores", "\(v)")) }
            return Tile(title: "GPU", value: Fmt.percent(g.device, places: 0), page: .gpu, graphs: [(.gpu, 100, "")], pairs: pairs)
        case .ram:
            guard let m = s.memory else { return nil }
            return Tile(title: "MEM", value: Fmt.percent(m.usedPercent), page: .memory, graphs: [(.memory, 100, "")],
                        pairs: [("used", Fmt.memory(m.used)), ("swap", Fmt.memory(m.swapUsed)), ("pressure", m.pressure?.label ?? "n/a"),
                                ("app", Fmt.memory(m.app)), ("wired", Fmt.memory(m.wired)), ("compressed", Fmt.memory(m.compressed)), ("cached", Fmt.memory(m.cached))])
        case .disk:
            // The overview has no axis, so each pair shares one scale to stay comparable by eye.
            let scale = rateScale(.diskRead, .diskWrite, floor: 1_000_000)
            return Tile(title: "DSK", value: s.disk.boot.map { "\(Fmt.percent($0.usedPercent)) full" } ?? "n/a", page: .disk,
                        graphs: [(.diskRead, scale, "read"), (.diskWrite, scale, "write")],
                        pairs: [("read", Fmt.rate(s.disk.readRate)), ("write", Fmt.rate(s.disk.writeRate)),
                                ("available", s.disk.boot.map { Fmt.bytes($0.available) } ?? "n/a"),
                                ("read total", Fmt.bytes(s.disk.sessionRead)), ("write total", Fmt.bytes(s.disk.sessionWritten))])
        case .net:
            let scale = rateScale(.netIn, .netOut, floor: 10_000)
            let total = s.network.inRate.flatMap { i in s.network.outRate.map { i + $0 } }
            return Tile(title: "NET", value: rate(total), page: .network, graphs: [(.netIn, scale, "down"), (.netOut, scale, "up")],
                        pairs: [("down", rate(s.network.inRate)), ("up", rate(s.network.outRate)),
                                (s.network.primary ?? "ip", s.network.primaryAddress ?? "offline"),
                                ("down total", Fmt.bytes(s.network.sessionIn)), ("up total", Fmt.bytes(s.network.sessionOut))])
        case .power:
            let p = s.power
            var pairs: [(String, String)] = []
            if let b = p.battery {
                pairs.append(("battery", Fmt.percent(b.percent, places: 0)))
                pairs.append((b.isCharging ? "full in" : b.onAC ? "source" : "left", b.isCharging || !b.onAC ? Fmt.minutes(b.minutesRemaining) : "adapter"))
            } else { pairs.append(("source", "adapter")) }
            pairs.append(("thermal", p.thermal.label))
            pairs.append(("low power", p.lowPowerMode ? "on" : "off"))
            return Tile(title: "PWR", value: p.systemWatts.map { Fmt.watts($0) } ?? p.battery.map { Fmt.percent($0.percent, places: 0) } ?? p.thermal.label,
                        page: .power, graphs: p.systemWatts == nil ? [] : [(.watts, wattScale, "")], pairs: pairs)
        }
    }

    private var wattScale: Double { Fmt.niceCeiling(history.stats(.watts, window: window)?.max ?? 0, floor: 10) }

    private mutating func overview(_ r: Rect, _ s: Snapshot) {
        let tiles = prefs.order.compactMap { tile($0, s) }
        guard !tiles.isEmpty else { return }
        let columns = r.w >= 110 ? 2 : 1
        let rows = (tiles.count + columns - 1) / columns
        // Boxes share borders, so n boxes need n+1 lines plus their contents.
        let usable = r.h - 1
        for (i, tile) in tiles.enumerated() {
            let column = i % columns, row = i / columns
            let y0 = r.y + usable * row / rows, y1 = r.y + usable * (row + 1) / rows
            let x0 = r.x + (r.w - 1) * column / columns
            let x1 = tiles.count % columns != 0 && i == tiles.count - 1 ? r.x + r.w - 1 : r.x + (r.w - 1) * (column + 1) / columns
            draw(tile, in: Rect(x0, y0, x1 - x0 + 1, y1 - y0 + 1))
        }
    }

    private mutating func draw(_ tile: Tile, in r: Rect) {
        let spoken = "\(tile.title) \(tile.value), " + tile.pairs.prefix(3).map { "\($0.0) \($0.1)" }.joined(separator: ", ")
        frame.panel(r, title: tile.title, value: tile.value, action: .go(tile.page), hint: spoken)
        let inner = r.inset(2, 1)
        let textWidth = min(22, inner.w / 2)
        let graphWidth = inner.w - textWidth - 2
        for (i, item) in tile.pairs.prefix(inner.h).enumerated() {
            frame.pair(inner.x + inner.w - textWidth, inner.y + i, textWidth, item.0, item.1)
        }
        guard !tile.graphs.isEmpty else { return }
        let gap = 2, each = (graphWidth - gap * (tile.graphs.count - 1)) / tile.graphs.count
        for (i, graph) in tile.graphs.enumerated() {
            let area = Rect(inner.x + i * (each + gap), inner.y, each, inner.h)
            frame.area(area, series(graph.metric, cells: area.w), scale: graph.scale)
            if !graph.label.isEmpty { frame.grid.put(area.x, area.y, graph.label + " ") }
        }
    }

    // MARK: Pages

    /// Splits a page into stacked boxes that share borders. `nil` heights take what is left.
    private func stack(_ r: Rect, _ heights: [Int?]) -> [Rect] {
        let borders = heights.count + 1
        let fixed = heights.compactMap { $0 }.reduce(0, +)
        let flexible = heights.filter { $0 == nil }.count
        let spare = max(r.h - borders - fixed, 0)
        var y = r.y, used = 0, result: [Rect] = []
        for h in heights {
            let inner: Int
            if let h { inner = h } else { used += 1; inner = spare * used / flexible - spare * (used - 1) / flexible }
            result.append(Rect(r.x, y, r.w, inner + 2))
            y += inner + 1
        }
        return result
    }

    private mutating func cpu(_ r: Rect, _ s: Snapshot) {
        guard let c = s.cpu else {
            guard s.interval == 0 else { return unavailable(r, "CPU") }
            // The first reading after launch or wake has nothing to compare with yet.
            frame.panel(r, title: "CPU")
            frame.grid.put(r.x + 2, r.y + 2, "reading sensors ...")
            return
        }
        let columns = max(1, min((r.w - 4) / 20, c.cores.count <= 16 ? 2 : c.cores.count <= 24 ? 3 : 4))
        let coreRows = min((c.cores.count + columns - 1) / columns, max(r.h - 14, 1))
        let boxes = stack(r, [nil, coreRows, 3])
        frame.panel(boxes[0], title: "CPU", value: Fmt.percent(c.total))
        chart(boxes[0].inset(2, 1), .cpu, scale: 100, detail: { Fmt.percent($0) }) { Fmt.decimal($0, 0) + "%" }

        frame.panel(boxes[1], title: "CORES", value: s.host.coreSummary)
        let inner = boxes[1].inset(2, 1)
        let gap = 2, cell = (inner.w - gap * (columns - 1)) / columns
        for (i, load) in c.cores.enumerated() where i / coreRows < columns {
            let x = inner.x + (i / coreRows) * (cell + gap), y = inner.y + i % coreRows
            let kind = i < s.host.coreKinds.count ? s.host.coreKinds[i] : ""
            let name = "\(kind)\(i)"
            frame.grid.putRight(x + 3, y, name)
            frame.meter(x + 4, y, cell - 4, percent: load, text: Fmt.percent(load, places: 0))
            frame.say(Rect(x, y, cell, 1), "Core \(name) \(Fmt.percent(load, places: 0))")
        }

        frame.panel(boxes[2], title: "DETAIL")
        frame.table(boxes[2].inset(2, 1), columns: 3, [
            ("user", Fmt.percent(c.user)), ("system", Fmt.percent(c.system)), ("idle", Fmt.percent(c.idle)),
            ("load 1m", Fmt.decimal(c.load1, 2)), ("load 5m", Fmt.decimal(c.load5, 2)), ("load 15m", Fmt.decimal(c.load15, 2)),
            ("processes", c.processes.map(String.init) ?? "n/a"), ("threads", c.threads.map(String.init) ?? "n/a"), ("up", Fmt.uptime(s.uptime)),
        ])
        frame.say(boxes[2], "CPU \(Fmt.percent(c.total)), user \(Fmt.percent(c.user)), system \(Fmt.percent(c.system)), idle \(Fmt.percent(c.idle))")
    }

    private mutating func gpu(_ r: Rect, _ s: Snapshot) {
        guard let busiest = s.gpus.max(by: { $0.device < $1.device }) else { return unavailable(r, "GPU") }
        let listed = Array(s.gpus.prefix(max((r.h - 10) / 3, 1)))
        let boxes = stack(r, [nil] + Array(repeating: 3, count: listed.count))
        frame.panel(boxes[0], title: "GPU", value: Fmt.percent(busiest.device, places: 0))
        chart(boxes[0].inset(2, 1), .gpu, scale: 100) { Fmt.decimal($0, 0) + "%" }
        for (g, box) in zip(listed, boxes.dropFirst()) {
            frame.panel(box, title: g.name.uppercased(), value: g.cores.map { "\($0) cores" } ?? "")
            frame.table(box.inset(2, 1), columns: 2, [
                ("device", Fmt.percent(g.device, places: 0)), ("renderer", Fmt.percent(g.renderer, places: 0)), ("tiler", Fmt.percent(g.tiler, places: 0)),
                ("memory in use", g.memoryInUse.map(Fmt.memory) ?? "n/a"), ("memory allocated", g.memoryAllocated.map(Fmt.memory) ?? "n/a"),
            ])
            frame.say(box, "\(g.name) \(Fmt.percent(g.device, places: 0))")
        }
    }

    private mutating func memory(_ r: Rect, _ s: Snapshot) {
        guard let m = s.memory else { return unavailable(r, "MEMORY") }
        let boxes = stack(r, [nil, 4, 5])
        frame.panel(boxes[0], title: "MEMORY", value: Fmt.percent(m.usedPercent))
        chart(boxes[0].inset(2, 1), .memory, scale: 100, detail: { Fmt.percent($0) }) { Fmt.decimal($0, 0) + "%" }

        frame.panel(boxes[1], title: "MAP", value: "\(Fmt.memory(m.used)) of \(Fmt.memory(m.total))")
        let bar = boxes[1].inset(2, 1)
        let parts: [(String, Unicode.Scalar, UInt64)] = [("app", "█", m.app), ("wired", "▓", m.wired), ("compressed", "▒", m.compressed), ("cached", "░", m.cached)]
        var start = 0.0
        func column(_ bytes: Double) -> Int { Int(min(bytes / max(Double(m.total), 1), 1) * Double(bar.w) + 0.5) }
        for (_, texture, size) in parts {
            let x0 = column(start)
            start += Double(size)
            let x1 = column(start)
            for x in x0..<max(x1, x0) { frame.grid[bar.x + x, bar.y] = Cell(scalar: texture); frame.grid[bar.x + x, bar.y + 1] = Cell(scalar: texture) }
        }
        var x = bar.x
        for (name, texture, _) in parts {
            frame.grid[x, bar.y + 3] = Cell(scalar: texture)
            x = frame.grid.put(x + 2, bar.y + 3, name) + 3
        }
        frame.grid.put(x, bar.y + 3, "free")

        frame.panel(boxes[2], title: "DETAIL", value: "pressure \(m.pressure?.label ?? "n/a")")
        frame.table(boxes[2].inset(2, 1), columns: 2, [
            ("app", Fmt.memory(m.app)), ("wired", Fmt.memory(m.wired)), ("compressed", Fmt.memory(m.compressed)), ("cached files", Fmt.memory(m.cached)), ("free", Fmt.memory(m.free)),
            ("swap used", Fmt.memory(m.swapUsed)), ("swap in", Fmt.rate(m.swapInRate)), ("swap out", Fmt.rate(m.swapOutRate)),
            ("compression", m.compressionRatio.map { Fmt.decimal($0, 2) + "x" } ?? "n/a"), ("available", Fmt.memory(m.available)),
        ])
        frame.say(boxes[2], "Memory used \(Fmt.memory(m.used)) of \(Fmt.memory(m.total)), pressure \(m.pressure?.label ?? "unknown"), swap \(Fmt.memory(m.swapUsed))")
    }

    private mutating func disk(_ r: Rect, _ s: Snapshot) {
        let d = s.disk
        let rows = min(d.volumes.count, max(min(r.h - 13, 8), 1))
        let boxes = stack(r, [nil, nil, rows + 1])
        frame.panel(boxes[0], title: "READ", value: ratePair(d.readRate, d.readOps))
        chart(boxes[0].inset(2, 1), .diskRead, scale: rateScale(.diskRead, floor: 1_000_000), detail: { Fmt.rate($0) }) { Fmt.axisRate($0) }
        frame.panel(boxes[1], title: "WRITE", value: ratePair(d.writeRate, d.writeOps))
        chart(boxes[1].inset(2, 1), .diskWrite, scale: rateScale(.diskWrite, floor: 1_000_000), detail: { Fmt.rate($0) }) { Fmt.axisRate($0) }
        frame.say(boxes[0], "Reading \(Fmt.rate(d.readRate))"); frame.say(boxes[1], "Writing \(Fmt.rate(d.writeRate))")

        frame.panel(boxes[2], title: "VOLUMES", value: d.boot.flatMap { $0.purgeable > 0 ? "\(Fmt.bytes($0.purgeable)) purgeable" : nil } ?? "")
        let inner = boxes[2].inset(2, 1)
        let sizes = 11, nameWidth = min(max(inner.w / 4, 12), 28)
        let meterX = inner.x + nameWidth + 1, meterWidth = inner.w - nameWidth - 1 - sizes * 2
        frame.grid.put(inner.x, inner.y, "name")
        frame.grid.putRight(inner.x + inner.w - sizes, inner.y, "avail")
        frame.grid.putRight(inner.x + inner.w, inner.y, "size")
        for (i, v) in d.volumes.prefix(rows).enumerated() {
            let y = inner.y + 1 + i
            frame.grid.put(inner.x, y, v.name, .bold, maxWidth: nameWidth)
            frame.meter(meterX, y, meterWidth, percent: v.usedPercent, text: Fmt.percent(v.usedPercent))
            frame.grid.putRight(inner.x + inner.w - sizes, y, Fmt.bytes(v.available))
            frame.grid.putRight(inner.x + inner.w, y, Fmt.bytes(v.total))
            frame.say(Rect(inner.x, y, inner.w, 1), "\(v.name), \(Fmt.percent(v.usedPercent)) full, \(Fmt.bytes(v.available)) available of \(Fmt.bytes(v.total))")
        }
    }

    private func ratePair(_ bytes: Double?, _ ops: Double?) -> String {
        guard let ops else { return Fmt.rate(bytes) }
        return "\(Fmt.rate(bytes))  \(Fmt.decimal(ops, 0)) iops"
    }

    private mutating func network(_ r: Rect, _ s: Snapshot) {
        let n = s.network
        let rows = max(min(n.interfaces.count, max(min(r.h - 14, 6), 1)), 1)
        let boxes = stack(r, [nil, nil, rows + 2])
        let format: (Double) -> String = { [bits = prefs.networkBits] in Fmt.axisRate($0, bits: bits) }
        let exact: (Double) -> String = { [bits = prefs.networkBits] in Fmt.rate($0, bits: bits) }
        frame.panel(boxes[0], title: "DOWN", value: rate(n.inRate))
        chart(boxes[0].inset(2, 1), .netIn, scale: rateScale(.netIn, floor: 10_000), detail: exact, label: format)
        frame.panel(boxes[1], title: "UP", value: rate(n.outRate))
        chart(boxes[1].inset(2, 1), .netOut, scale: rateScale(.netOut, floor: 10_000), detail: exact, label: format)
        frame.say(boxes[0], "Down \(rate(n.inRate))"); frame.say(boxes[1], "Up \(rate(n.outRate))")

        frame.panel(boxes[2], title: "PORTS", value: n.router.map { "router \($0)" } ?? "")
        let inner = boxes[2].inset(2, 1)
        let columns = [inner.x, inner.x + 7, inner.x + inner.w - 39]
        for (i, port) in n.interfaces.prefix(rows).enumerated() {
            let y = inner.y + i
            frame.grid.put(columns[0], y, port.id, .bold, maxWidth: 6)
            frame.grid.put(columns[1], y, port.label, maxWidth: columns[2] - columns[1] - 1)
            frame.grid.put(columns[2], y, port.address ?? "-", maxWidth: 15)
            frame.grid.putRight(inner.x + inner.w - 11, y, Fmt.linkSpeed(port.linkSpeed))
            frame.grid.putRight(inner.x + inner.w, y, rate(port.inRate + port.outRate))
            frame.say(Rect(inner.x, y, inner.w, 1), "\(port.label), \(port.address ?? "no address"), \(rate(port.inRate + port.outRate))")
        }
        if n.interfaces.isEmpty { frame.grid.put(inner.x, inner.y, "offline") }
        frame.table(Rect(inner.x, inner.y + rows + 1, inner.w, 1), columns: 2, [
            ("down since launch", Fmt.bytes(n.sessionIn)), ("up since launch", Fmt.bytes(n.sessionOut)),
        ])
    }

    private mutating func power(_ r: Rect, _ s: Snapshot) {
        let p = s.power
        let boxes = stack(r, p.battery == nil ? [nil, 3] : [nil, 3, 4])
        frame.panel(boxes[0], title: "SYSTEM POWER", value: Fmt.watts(p.systemWatts))
        if p.systemWatts != nil {
            chart(boxes[0].inset(2, 1), .watts, scale: wattScale, detail: { Fmt.watts($0) }) { Fmt.decimal($0, $0 < 10 && $0 != $0.rounded() ? 1 : 0) + " W" }
        } else {
            frame.grid.put(boxes[0].x + 2, boxes[0].y + 2, "this Mac does not report its power draw")
        }
        frame.panel(boxes[1], title: "THERMAL", value: p.thermal.label)
        let inner = boxes[1].inset(2, 1)
        frame.table(inner, columns: 2, [
            ("thermal state", p.thermal.label), ("low power mode", p.lowPowerMode ? "on" : "off"),
            ("source", p.battery.map { $0.onAC ? "adapter" : "battery" } ?? "adapter"),
            ("system", Fmt.watts(p.systemWatts)), ("adapter in", Fmt.watts(p.adapterWatts)),
            // The Mac refreshes this about once a minute, so say how old the number is.
            ("measured", p.age.map { "\(Fmt.decimal($0, 0)) s ago" } ?? "n/a"),
        ])
        frame.say(boxes[1], "Thermal state \(p.thermal.label), system power \(Fmt.watts(p.systemWatts))")
        if let b = p.battery {
            frame.panel(boxes[2], title: "BATTERY", value: Fmt.percent(b.percent, places: 0))
            let area = boxes[2].inset(2, 1)
            frame.meter(area.x, area.y, area.w, percent: b.percent, text: Fmt.percent(b.percent, places: 0))
            frame.table(Rect(area.x, area.y + 1, area.w, 3), columns: 2, [
                ("state", b.isCharging ? "charging" : b.onAC ? "on adapter" : "discharging"),
                (b.isCharging ? "full in" : "time left", Fmt.minutes(b.minutesRemaining)),
                ("temperature", b.celsius.map { Fmt.decimal($0, 1) + " C" } ?? "n/a"),
                ("health", Fmt.percent(b.healthPercent)), ("cycles", b.cycles.map(String.init) ?? "n/a"),
            ])
            frame.say(boxes[2], "Battery \(Fmt.percent(b.percent, places: 0)), \(b.isCharging ? "charging" : b.onAC ? "on adapter" : "discharging")")
        }
    }

    private mutating func unavailable(_ r: Rect, _ what: String) {
        frame.panel(r, title: what, value: "n/a")
        frame.grid.put(r.x + 2, r.y + 2, "this Mac does not report \(what == "GPU" ? "GPU" : what.lowercased()) readings")
    }

    // MARK: Settings

    private mutating func settings(_ r: Rect) {
        frame.panel(r, title: "SETTINGS", value: "arrows + space")
        let items = SettingID.all(order: prefs.order)
        let inner = r.inset(2, 1)
        var lines: [(heading: String?, index: Int?)] = []
        for (i, item) in items.enumerated() {
            switch item {
            case .layout: lines.append(("MENU BAR", nil))
            case .interval: lines.append(("GENERAL", nil))
            case .alerts: lines.append(("ALERTS", nil))
            default: break
            }
            lines.append((nil, i))
        }
        // Keep the highlighted row in view when the list is taller than the screen.
        let cursorLine = lines.firstIndex { $0.index == state.cursor } ?? 0
        let offset = min(max(cursorLine - inner.h + 2, 0), max(lines.count - inner.h, 0))
        for (row, line) in lines.dropFirst(offset).prefix(inner.h).enumerated() {
            let y = inner.y + row
            if let heading = line.heading { frame.grid.put(inner.x, y, heading, .bold); continue }
            guard let i = line.index else { continue }
            setting(items[i], index: i, x: inner.x + 2, y: y, width: min(inner.w - 2, 72))
        }
        if lines.count > inner.h + offset { frame.grid.putRight(r.x + r.w - 2, r.y + r.h - 1, " more ") }
    }

    private mutating func setting(_ item: SettingID, index: Int, x: Int, y: Int, width: Int) {
        func amount(_ a: Prefs.Amount) -> String { a.rawValue }
        var checkbox: Bool?
        let name: String, value: String
        switch item {
        case .layout:
            name = "layout"
            value = switch prefs.layout { case .rotate: "one item, rotating"; case .inline: "one item, all gauges"; case .split: "one item per gauge" }
        case .gauge(let g): name = g.name; value = ""; checkbox = prefs.shown.contains(g)
        case .sparkline: name = "graph beside the number"; value = ""; checkbox = prefs.sparkline
        case .rotation: name = "rotate every"; value = "\(prefs.rotationSeconds) s"
        case .memoryAmount: name = "memory shows"; value = amount(prefs.memoryAmount)
        case .diskAmount: name = "disk shows"; value = amount(prefs.diskAmount)
        case .networkUnit: name = "network unit"; value = prefs.networkBits ? "bits" : "bytes"
        case .interval: name = "sample every"; value = "\(Fmt.decimal(prefs.sampleInterval, prefs.sampleInterval < 1 ? 1 : 0)) s"
        case .textSize: name = "text size"; value = "\(prefs.textSize) pt"
        case .hotkey: name = "shortcut ctrl-opt-cmd-M shows the panel"; value = ""; checkbox = prefs.hotkey
        case .keepOnTop: name = "keep the window on top"; value = ""; checkbox = prefs.keepOnTop
        case .launchAtLogin: name = "launch at login" + (state.launchAtLogin == "needs approval" ? "  (allow in System Settings)" : ""); value = ""; checkbox = state.launchAtLogin != "off"
        case .alerts: name = "notify me" + (state.alertsBlocked && prefs.alerts ? "  (blocked in System Settings)" : ""); value = ""; checkbox = prefs.alerts
        case .cpuAlert: name = "when CPU stays above"; value = "\(prefs.cpuAlert)%"
        case .diskAlert: name = "when free disk falls below"; value = "\(prefs.diskAlert)%"
        case .reset: name = "reset all settings"; value = ""
        }
        let selected = state.cursor == index
        let row = Rect(x - 1, y, width + 1, 1)
        let spoken: Region.Role
        if let checkbox {
            frame.grid.put(x, y, (checkbox ? "[x] " : "[ ] ") + name, maxWidth: width)
            spoken = .checkbox(on: checkbox)
        } else if value.isEmpty {
            frame.grid.put(x, y, "[ \(name) ]")
            spoken = .button
        } else {
            frame.grid.put(x, y, name)
            frame.grid.putRight(x + width - 1, y, "< \(value) >")
            spoken = .value(value)
        }
        if selected { frame.grid.restyle(row, .reverse) }
        frame.regions.append(Region(rect: row, action: .adjust(item, 1), label: name, role: spoken))
        if case .gauge(let g) = item {
            let up = Rect(x + width - 8, y, 3, 1), down = Rect(x + width - 4, y, 3, 1)
            let style: Style = selected ? .reverse : []
            if prefs.order.first != g { frame.grid.put(up.x, y, "[↑]", style); frame.regions.append(Region(rect: up, action: .move(g, -1), label: "Move \(g.name) earlier", role: .button)) }
            if prefs.order.last != g { frame.grid.put(down.x, y, "[↓]", style); frame.regions.append(Region(rect: down, action: .move(g, 1), label: "Move \(g.name) later", role: .button)) }
        } else if !value.isEmpty {
            let less = Rect(x + width - 5 - value.count, y, 2, 1)
            frame.regions.append(Region(rect: less, action: .adjust(item, -1), label: "Previous \(name)", role: .button))
        }
    }

    // MARK: Help

    private mutating func help(_ r: Rect) {
        let boxes = stack(r, [10, nil])
        frame.panel(boxes[0], title: "KEYS")
        let keys = [("1-7", "pick a monitor"), ("tab", "next monitor"), ("w", "graph time span"), ("p", "pause / resume"), ("o", "open in a window"),
                    ("y", "copy screen as text"), ("e", "copy history as CSV"), ("s", "settings"), ("q", "close (esc works too)"), ("Q", "quit Frictionless")]
        let area = boxes[0].inset(2, 1)
        for (i, item) in keys.enumerated() {
            frame.grid.put(area.x, area.y + i, item.0, .bold)
            frame.grid.put(area.x + 6, area.y + i, item.1)
        }
        frame.say(boxes[0], keys.map { "\($0.0): \($0.1)" }.joined(separator: ". "))

        frame.panel(boxes[1], title: "ABOUT", value: state.version)
        let about = boxes[1].inset(2, 1)
        let lines = ["Frictionless Monitor by William Azada. All rights reserved.", "",
                     "Runs in the App Sandbox with no network access.",
                     "Nothing is collected and nothing leaves this Mac.", "",
                     "avail    = free now + what macOS can purge, as in Finder",
                     "mem used = app + wired + compressed, as in Activity Monitor",
                     "net      = physical ports only, VPNs are not added twice"]
        for (i, line) in lines.enumerated() where i < about.h { frame.grid.put(about.x, about.y + i, line, maxWidth: about.w) }
        frame.say(about, lines.filter { !$0.isEmpty }.joined(separator: ". "))
        let y = about.y + about.h - 1
        if about.h > lines.count {
            var x = about.x
            for (text, action, label) in [("[ source ]", Action.open(.source), "Source code on GitHub"), ("[ support ]", .open(.support), "Get support"),
                                          ("[ quit ]", .quit, "Quit Frictionless")] {
                frame.grid.put(x, y, text, .bold)
                frame.regions.append(Region(rect: Rect(x, y, text.count, 1), action: action, label: label, role: .button))
                x += text.count + 2
            }
        }
    }
}
