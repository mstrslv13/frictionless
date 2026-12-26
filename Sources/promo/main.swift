import AppKit
import FrictionlessCore
import FrictionlessUI

/// Renders App Store artwork with the shipping UI code and invented readings.
///   promo page <page> <columns> <rows> <pointSize> <out.png>
///   promo stills <directory>
///   promo video <tour|menubar|header|search>     raw RGBX frames on stdout, for ffmpeg
let arguments = Array(CommandLine.arguments.dropFirst())
let header = CGRect(x: 1097, y: 493, width: 1646, height: 661)
let search = CGRect(x: 836, y: 765, width: 2168, height: 1030)
let universal = CGRect(x: 1921, y: 660, width: 1402, height: 962)

@MainActor
func screen(_ page: Page, _ demo: Demo, _ prefs: Prefs, _ columns: Int, _ rows: Int, window: Bool = true, _ change: (inout ViewState) -> Void = { _ in }) -> Grid {
    var state = ViewState()
    state.page = page; state.version = "2.0.0"; state.timeZone = Demo.zone; state.inWindow = window
    change(&state)
    return Screen.render(snapshot: demo.latest, history: demo.history, prefs: prefs, state: state, width: columns, height: rows).grid
}

func demo(at seconds: Int, step: Double = 1) -> Demo {
    var demo = Demo()
    for _ in 0..<Int(Double(seconds + Demo.lead) / step) { demo.step(step) }
    return demo
}

var everything = Prefs()
everything.shown = Set(Gauge.allCases)
everything.layout = .inline

@MainActor
func stills(_ directory: String) {
    let width = 2880, height = 1800
    let shots: [(name: String, page: Page, headline: String, line: String, seconds: Int)] = [
        ("1-overview", .overview, "YOUR WHOLE MAC, ONE SCREEN", "CPU, GPU, memory, disk, network and power, live.", 222),
        ("3-cpu", .cpu, "EVERY CORE, EVERY SECOND", "Performance and efficiency cores, load, processes and threads.", 236),
        ("4-memory", .memory, "SEE WHERE MEMORY GOES", "Apps, wired, compressed, cached and free. It all adds up.", 330),
        ("5-network", .network, "WATCH THE TRAFFIC", "Each port counted once. Your VPN is never added twice.", 300),
        ("6-disk", .disk, "KNOW YOUR DISKS", "Live reads and writes, and the space you really have left.", 300),
        ("7-settings", .settings, "NO MOUSE NEEDED", "Arrow keys, space, done. Clicking works too.", 300),
        ("8-privacy", .help, "NOTHING LEAVES YOUR MAC", "Sandboxed, with no network access and nothing collected.", 300),
    ]
    let painter = GridPainter(pointSize: 36, scale: 1)
    let columns = 116, rows = 28
    let size = painter.size(columns: columns, rows: rows), left = ((CGFloat(width) - size.width) / 2).rounded()
    func heading(_ c: Canvas, _ headline: String, _ line: String) {
        let pitch = min((size.width / CGFloat(PixelFont.width(headline))).rounded(.down), 20)
        c.headline(headline, x: left + 8, y: 112, pitch: pitch)
        c.text(line, x: left + 8, y: 112 + pitch * 7 + 44, size: 46)
    }
    for shot in shots {
        let c = Canvas(width, height)
        heading(c, shot.headline, shot.line)
        c.grid(screen(shot.page, demo(at: shot.seconds), everything, columns, rows) { if shot.page == .settings { $0.cursor = 0 } }, painter, x: left, y: CGFloat(height) - size.height - 84)
        c.write("\(directory)/screenshots/\(shot.name).png")
    }

    // The menu bar, enlarged, with the panel hanging from it.
    let c = Canvas(width, height), d = demo(at: 222)
    heading(c, "ALWAYS IN THE MENU BAR", "Every gauge has its own live graph. Click for the full picture.")
    let strip = GaugeStrip(everything.visible, snapshot: d.latest, history: d.history, prefs: everything, color: .white)
    let scale = ((size.width - 16) / strip.width * 100).rounded(.down) / 100
    let barTop: CGFloat = 440, barHeight = GaugeStrip.height * scale + 28
    c.strip(strip, x: left + 8, y: barTop + 14, scale: scale)
    c.fill(CGRect(x: 0, y: barTop + barHeight, width: CGFloat(width), height: 3))
    let small = GridPainter(pointSize: 33, scale: 1), panel = small.size(columns: 76, rows: 28)
    c.grid(screen(.overview, d, everything, 76, 28, window: false), small, x: left + size.width - panel.width, y: barTop + barHeight + 22)
    for (i, line) in ["one item", "that rotates", "", "one item", "with everything", "", "one item", "per gauge", "", "graphs on", "or off"].enumerated() where !line.isEmpty {
        c.text(line, x: left + 8, y: barTop + barHeight + 80 + CGFloat(i) * 62, size: 46, style: i % 3 == 0 ? .bold : [])
    }
    c.write("\(directory)/screenshots/2-menu-bar.png")

    let head = Canvas(3840, 1646); Poster.name(head, safe: header, phase: 0.08); head.write("\(directory)/header-3840x1646.png")
    let wide = Canvas(5244, 2950); Poster.name(wide, safe: universal, phase: 0.08); wide.write("\(directory)/universal-5244x2950.png")
    let find = Canvas(3840, 2560); Poster.readings(find, safe: search, phase: 0.31); find.write("\(directory)/search-3840x2560.png")
}

/// Calls `frame` for every video frame with the time in seconds.
@MainActor
func film(_ canvas: Canvas, seconds: Double, _ frame: (Double) -> Void) {
    for i in 0..<Int(seconds * 30) { frame(Double(i) / 30); canvas.emit() }
}

@MainActor
func video(_ name: String) {
    switch name {
    case "header":
        let c = Canvas(3840, 1646)
        film(c, seconds: 12) { Poster.name(c, safe: header, phase: $0 / 12) }
    case "search":
        let c = Canvas(3840, 2560)
        film(c, seconds: 12) { Poster.readings(c, safe: search, phase: $0 / 12) }
    case "tour": tour()
    case "menubar": menuBar()
    default: fatalError("unknown video")
    }
}

/// Types a caption at 30 characters a second, with a block cursor while typing.
@MainActor
func caption(_ c: Canvas, _ text: String, _ elapsed: Double, x: CGFloat, y: CGFloat) {
    let shown = min(Int(elapsed * 30), text.count)
    c.headline(String(text.prefix(shown)) + (shown < text.count ? "_" : ""), x: x, y: y, pitch: 9)
}

@MainActor
func tour() {
    let c = Canvas(1920, 1080)
    let painter = GridPainter(pointSize: 26, scale: 1), columns = 112, rows = 28
    let size = painter.size(columns: columns, rows: rows), left = ((1920 - size.width) / 2).rounded()
    let scenes: [(until: Double, page: Page, caption: String)] = [
        (4, .overview, "YOUR WHOLE MAC, ONE SCREEN"), (8.5, .cpu, "EVERY CORE, EVERY SECOND"), (12.5, .memory, "SEE WHERE MEMORY GOES"),
        (16.5, .disk, "KNOW YOUR DISKS"), (21, .network, "WATCH THE TRAFFIC"), (24.5, .power, "WATTS, BATTERY, HEAT"), (28, .overview, "WHITE ON BLACK. THAT IS IT."),
    ]
    var prefs = everything
    prefs.windowMinutes = 1; prefs.sampleInterval = 0.5
    var d = demo(at: 190, step: 0.5), ticks = 0
    film(c, seconds: 28) { t in
        while Double(ticks) * 0.5 < t { d.step(0.5); ticks += 1 }
        let i = scenes.firstIndex { t < $0.until } ?? scenes.count - 1
        c.clear()
        caption(c, scenes[i].caption, t - (i == 0 ? 0 : scenes[i - 1].until), x: left + 6, y: 44)
        c.grid(screen(scenes[i].page, d, prefs, columns, rows), painter, x: left, y: 1080 - size.height - 20)
    }
}

@MainActor
func menuBar() {
    let c = Canvas(1920, 1080)
    // The panel at its real 64 columns.
    let painter = GridPainter(pointSize: 24, scale: 1), columns = Screen.minimumWidth, rows = Screen.minimumHeight
    let size = painter.size(columns: columns, rows: rows)
    var prefs = everything
    prefs.windowMinutes = 1; prefs.sampleInterval = 0.5; prefs.rotationSeconds = 2
    var d = demo(at: 190, step: 0.5), ticks = 0
    /// What is pressed, and when. Every step is something the app really does.
    let keys: [(at: Double, key: String)] = [(3, "CLICK"), (7, "2"), (9.5, "4"), (12, "S"), (14, "RIGHT"), (16, "RIGHT"), (18.5, "RIGHT"), (20.5, "ESC")]
    let captions: [(until: Double, text: String)] = [(3, "ALWAYS IN THE MENU BAR"), (7, "CLICK FOR EVERYTHING"), (12, "OR STAY ON THE KEYBOARD"), (20.5, "SHOW IT YOUR WAY"), (23, "FRICTIONLESS MONITOR")]
    film(c, seconds: 23) { t in
        while Double(ticks) * 0.5 < t { d.step(0.5); ticks += 1 }
        prefs.layout = (14..<16).contains(t) ? .split : (16..<18.5).contains(t) ? .rotate : .inline
        c.clear()
        let i = captions.firstIndex { t < $0.until } ?? captions.count - 1
        caption(c, captions[i].text, t - (i == 0 ? 0 : captions[i - 1].until), x: 60, y: 44)

        let gauges = prefs.visible, scale: CGFloat = 2.8, right: CGFloat = 1860
        let barTop: CGFloat = 130, barBottom = (barTop + GaugeStrip.height * scale + 16).rounded()
        @MainActor func strip(_ shown: [Gauge], reserving: [Gauge] = []) -> GaugeStrip {
            GaugeStrip(shown, reserving: reserving, snapshot: d.latest, history: d.history, prefs: prefs, color: .white)
        }
        // Separate items sit a little further apart, as macOS spaces them.
        let strips = prefs.layout == .split ? gauges.map { strip([$0]) } : [prefs.layout == .inline ? strip(gauges) : strip([gauges[Int(t / 2) % gauges.count]], reserving: gauges)]
        var x = right
        for item in strips.reversed() {
            x -= item.width * scale
            c.strip(item, x: x, y: barTop + 8, scale: scale)
            x -= 17 * scale
        }
        c.fill(CGRect(x: 0, y: barBottom, width: 1920, height: 2))

        if t >= 3, t < 20.5 {
            let page: Page = t < 7 ? .overview : t < 9.5 ? .cpu : t < 12 ? .memory : .settings
            c.grid(screen(page, d, prefs, columns, rows, window: false), painter, x: right - size.width, y: barBottom + 8)
        }
        if let press = keys.last(where: { t >= $0.at && t < $0.at + 2.2 }) {
            let pitch: CGFloat = 18, width = CGFloat(PixelFont.width(press.key)) * pitch
            let box = CGRect(x: 60, y: 480, width: width + 100, height: 7 * pitch + 100)
            c.fill(box); c.fill(box.insetBy(dx: 6, dy: 6), white: false)
            c.headline(press.key, x: box.minX + 52, y: box.minY + 52, pitch: pitch)
        }
    }
}

switch arguments.first {
case "page":
    guard arguments.count == 6, let page = Page(rawValue: arguments[1]), let w = Int(arguments[2]), let h = Int(arguments[3]), let pt = Double(arguments[4]) else { fatalError("usage") }
    let painter = GridPainter(pointSize: pt * 2, scale: 1), size = painter.size(columns: w, rows: h)
    let c = Canvas(Int(size.width), Int(size.height))
    c.grid(screen(page, demo(at: 330), Prefs(), w, h), painter, x: 0, y: 0)
    c.write(arguments[5])
case "stills" where arguments.count == 2: stills(arguments[1])
case "video" where arguments.count == 2: video(arguments[1])
default: print("usage: promo page <page> <columns> <rows> <pointSize> <out.png> | stills <directory> | video <tour|menubar|header|search>")
}
