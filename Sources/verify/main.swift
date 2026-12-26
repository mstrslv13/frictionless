import Foundation
import FrictionlessCore

/// Averages readings over `seconds` and prints them as key=value, for Scripts/verify-accuracy.sh.
let seconds = Double(CommandLine.arguments.dropFirst().first ?? "10") ?? 10
let sampler = Sampler()
_ = await sampler.sample()
try await Task.sleep(for: .seconds(seconds))
let s = await sampler.sample()
func show(_ key: String, _ value: Any?) { print("\(key)=\(value.map { "\($0)" } ?? "n/a")") }
show("seconds", s.interval)
show("cpu_user", s.cpu?.user); show("cpu_system", s.cpu?.system); show("cpu_idle", s.cpu?.idle)
show("load1", s.cpu?.load1); show("processes", s.cpu?.processes); show("threads", s.cpu?.threads)
show("mem_wired", s.memory?.wired); show("mem_compressed", s.memory?.compressed); show("mem_free", s.memory?.free); show("mem_used", s.memory?.used); show("mem_app", s.memory?.app)
show("disk_read", s.disk.sessionRead); show("disk_written", s.disk.sessionWritten)
show("net_in", s.network.sessionIn); show("net_out", s.network.sessionOut)
show("boot_total", s.disk.boot?.total); show("boot_free", s.disk.boot?.free); show("watts", s.power.systemWatts)
