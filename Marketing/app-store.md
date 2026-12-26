# App Store text for 2.0

**Name** (30): Frictionless Monitor

**Subtitle** (30): Mac stats in plain text

**Promotional text** (170): Version 2.0 is a full rewrite. GPU, per-core CPU, disk speed, watts and battery join the menu bar, all in white on black.

**Keywords** (100): cpu,gpu,ram,memory,disk,network,battery,power,menu bar,terminal,system,usage,watts,cores,activity

**Category**: Utilities

**Support URL**: https://github.com/mstrslv13/frictionless/issues

## Description

Frictionless Monitor shows what your Mac is doing, in the style of a terminal. White text on black. No colors, no clutter.

Keep it in the menu bar as one item that rotates, one item with everything, or one item per gauge. Each number can have its own small live graph. Click it for the full picture, or open it as a window.

WHAT IT SHOWS
- CPU: total, user and system, every core, load, processes and threads
- GPU: device, renderer and tiler use, and memory
- Memory: app, wired, compressed, cached and free, plus swap and pressure
- Disk: read and write speed, and the space available on every volume
- Network: speed down and up, for each port, with your VPN never counted twice
- Power: watts, battery health and cycles, and thermal state

GPU and power readings appear on Macs that report them.

MADE FOR THE KEYBOARD
Number keys switch pages. Tab moves on. P pauses. Y copies the screen as text and E copies the history as CSV. Everything also works with a mouse, and with VoiceOver.

ALERTS WHEN YOU WANT THEM
Get a notification when CPU use stays high or disk space runs low. Both are off until you turn them on.

PRIVATE
The app runs in the App Sandbox with no network access. No account and no tracking. It collects nothing.

Works on Apple silicon and Intel Macs with macOS 13 or later.

## What's new in 2.0

Frictionless Monitor has been rewritten from the ground up.

- New look: white on black, like a terminal
- New pages for GPU and power, plus per-core CPU and disk speed
- A live graph beside each menu bar number
- Graph history up to an hour
- Optional alerts for high CPU use and low disk space
- Full keyboard control and VoiceOver support
- Copy a screen as text or the history as CSV
- More accurate network, memory and disk readings
- Fixes a crash after long uptimes and memory use that grew over time

The process list is gone, because App Store apps are not allowed to see or quit other apps. Your menu bar and login settings carry over.

## Notes for App Review

Frictionless Monitor is a menu bar app with no Dock icon. On first launch it opens a window; after that, click its menu bar item, or open the app again to bring the window back. No account is needed.

The only entitlement is the App Sandbox. Readings come from Mach host statistics, sysctl, and read-only IOKit registry properties. The app makes no network connections. Launch at login, notifications and the global shortcut are all off by default.

## App Privacy answer

Data Not Collected.

## Assets (`./Scripts/make-promo.sh` writes them to `Marketing/build`)

| File | Where it goes |
|---|---|
| `screenshots/1-8` | Mac screenshots, 2880x1800 |
| `preview-1-tour.mp4`, `preview-2-menu-bar.mp4` | Mac app previews, 1920x1080, poster frame at 5 s |
| `header-3840x1646` (png, mp4) | product page header |
| `search-3840x2560` (png, mp4), `search-1920x1280.mp4` | search results |
| `universal-5244x2950.png` | universal artwork |
| `icon-1024.png` | icon for web and press; the app carries its own |

The images are drawn by the app's own interface code with invented readings, so they show no real addresses or disks.
