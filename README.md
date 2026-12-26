# Frictionless Monitor

A system monitor for the Mac menu bar that looks like a terminal. White on black, nothing else.

![Overview page](Marketing/overview.png)

## What it shows

| Page | Readings |
|---|---|
| CPU | total, user, system, every core (performance and efficiency), load, processes, threads |
| GPU | device, renderer and tiler use, memory |
| Memory | app, wired, compressed, cached, free, swap, pressure |
| Disk | read and write speed, operations per second, every volume with purgeable space |
| Network | down and up speed, each port, link speed, router, totals |
| Power | watts, battery health and cycles, thermal state, Low Power Mode |

Graphs cover the last 1, 5, 15 or 60 minutes. Alerts for sustained CPU load and low disk space are off until you turn them on.

## Keys

`1`-`7` pages, `tab` next, `w` time span, `p` pause, `y` copy the screen as text, `e` copy history as CSV,
`o` open in a window, `s` settings, `?` help, `esc` close, `Q` quit.

## Requirements

macOS 13 or later, Apple silicon or Intel. GPU and power readings appear on Macs that report them.

## Privacy

The app runs in the App Sandbox with no network access. It collects nothing.

## How the numbers are made

- **CPU** is the change in kernel tick counters between two samples, safe across counter wrap.
- **Memory used** is app + wired + compressed, the same sum Activity Monitor shows.
- **Network** uses 64-bit interface counters from physical ports only, so VPN traffic is not counted twice.
- **Disk available** is free space plus what macOS can purge, as Finder shows it.
- **Watts** come from the Mac's own telemetry, which refreshes about once a minute. The power page shows each reading's age.

`./Scripts/verify-accuracy.sh` checks the readings against `top`, `vm_stat`, `netstat`, `df` and `sysctl` under load.

## Building

Needs Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
swift test                    # unit, layout and live sensor tests
./Scripts/qa-build.sh         # development build in build/
./Scripts/release.sh          # signed App Store package and DMG in build/release/
./Scripts/make-promo.sh       # App Store images and clips (needs ffmpeg)
```

`FrictionlessMonitor.xcodeproj` is generated from `project.yml`; edit that, then run `xcodegen`.

| Path | Contents |
|---|---|
| `Sources/FrictionlessCore` | sampling, history, alerts and the character-grid renderer |
| `Sources/FrictionlessUI` | draws the grid and the menu bar gauges |
| `App` | windows, menu bar items, settings |
| `Sources/promo`, `Sources/verify` | artwork and accuracy tools, not shipped |

## License

Copyright © 2025-2026 William Azada. All rights reserved. See [LICENSE](LICENSE). Bugs and requests: [issues](https://github.com/mstrslv13/frictionless/issues).
