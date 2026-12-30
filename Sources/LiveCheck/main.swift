// Exercises the real logo briefly and reports what the hardware did.
import Foundation
import LogoCore
import CoreGraphics
import IOKit.ps
setvbuf(stdout, nil, _IONBF, 0)
guard let logo = SystemLogo() else { print("not available"); exit(1) }
func duty(_ n: String) -> Double {
  let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/ioreg"); p.arguments = ["-r", "-n", n, "-w0"]; p.standardOutput = o; try! p.run()
  let s = String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
  func v(_ k: String) -> Double { s.split(separator: "\n").first { $0.contains("\"\(k)\"") }.flatMap { Double($0.split(separator: "=")[1].trimmingCharacters(in: .whitespaces)) } ?? 0 }
  if s.contains("\"enabled\" = No") { return 0 }
  return v("high-period") / max(1, v("high-period") + v("low-period")) }
func line(_ s: String) { print(s, String(format: "factor %.3f logo %.3f keyboard %.3f", logo.factor ?? -1, duty("bklb-backlight"), duty("kbd-backlight"))) }
func lid() -> String {
  let r = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain")); defer { IOObjectRelease(r) }
  let c = IORegistryEntryCreateCFProperty(r, "AppleClamshellState" as CFString, nil, 0)?.takeRetainedValue() as? Bool ?? false
  let locked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
  return (c ? "closed" : "open") + (locked ? " locked" : "")
}
print("keyboards:", logo.keyboardCount); line("start")
if CommandLine.arguments.contains("state") { exit(0) }
if CommandLine.arguments.contains("watch") {
  // Read only: one line a second for an hour. A jump in the clock means the Mac slept.
  let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
  let stop = Date() + 3600
  while Date() < stop {
    var lo = 9.0, hi = -1.0, turns = 0, last = logo.factor ?? 0, dir = 0
    for _ in 0..<40 { let v = logo.factor ?? -1; lo = min(lo, v); hi = max(hi, v)
      let d = v > last + 0.01 ? 1 : v < last - 0.01 ? -1 : 0; if d != 0 { if dir != 0 && d != dir { turns += 1 }; dir = d }; last = v; usleep(25000) }
    let info = IOPSCopyPowerSourcesInfo().takeRetainedValue(), ac = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? ?? "?"
    CFPreferencesAppSynchronize("local.logoglow" as CFString)
    func pref(_ k: String) -> String { CFPreferencesCopyAppValue(k as CFString, "local.logoglow" as CFString).map { "\($0)" } ?? "-" }
    print(f.string(from: Date()), String(format: "factor %.2f-%.2f turns %d logo %.3f kbd %.3f", lo, hi, turns, duty("bklb-backlight"), duty("kbd-backlight")),
      "lid=\(lid()) on=\(logo.isOn ?? false) \(ac) asleep=\(CGDisplayIsAsleep(CGMainDisplayID())) mode=\(pref("mode")) level=\(pref("level")) sched=\(pref("schedule"))")
  }
  exit(0)
}
if let i = CommandLine.arguments.firstIndex(of: "morse"), CommandLine.arguments.count > i + 1 {
  // Flashes a message on the real logo and reads it back from what the hardware reports.
  // "listen" only watches, for a message sent by the app.
  let m = Morse(CommandLine.arguments[i + 1]), listen = CommandLine.arguments.contains("listen"), level = 0.88
  let e = Engine(logo), done = DispatchSemaphore(value: 0), half = level / 2
  if !listen { e.run(.message(m, level: level, repeats: false) { if $0 == nil { done.signal() } }) }
  var seen: [(on: Double, gap: Double)] = [], lit = false, since = Date(), on = 0.0, kb = 1.0; let stop = Date() + m.seconds + 6; usleep(listen ? 0 : 900_000)
  while Date() < stop { let l = (logo.factor ?? 0) > half
    if l != lit { let d = Date().timeIntervalSince(since); if l { if on > 0 { seen.append((on, d)) } } else { on = d }; lit = l; since = Date() }
    if !listen, done.wait(timeout: .now()) == .success { break }; usleep(3000) }
  seen.append((on, 0)); kb = duty("kbd-backlight")
  var off: [Double] = []
  for (s, f) in zip(seen, m.flashes) {
    off.append(abs(s.on - f.on * Morse.unit)); if s.gap > 0 { off.append(abs(s.gap - f.gap * Morse.unit)) }
  }
  let worst = (off.max() ?? 0) * 1000, mean = off.reduce(0, +) / Double(max(1, off.count)) * 1000
  print("sent \(m.text), read \(Morse.decode(seen)), \(seen.count) of \(m.flashes.count) flashes")
  print(String(format: "timing off by %.0f ms at worst, %.0f ms on average, keyboard %.3f", worst, mean, kb))
  if !listen { print("restored:", e.finish(turnOn: true)) }; exit(0)
}
if CommandLine.arguments.contains("breathe") {
  let e = Engine(logo); e.run(.steady(0.88)); sleep(1)
  e.run(.loop(Patterns.steps(.breathe, level: 0.88)!)); let s = Date(); var lo = 1.0, kb = 1.0, at = 0.0
  while Date().timeIntervalSince(s) < 11 { let t = Date().timeIntervalSince(s), f = logo.factor ?? 0; lo = min(lo, f)
    if t >= at { print(String(format: "%4.1f %.2f ", t, f) + String(repeating: "#", count: Int(f * 60))); at += 0.2; kb = min(kb, duty("kbd-backlight")) }
    usleep(8000) }
  print(String(format: "lowest %.2f, dimmest keyboard %.3f, restored %@", lo, kb, "\(e.finish(turnOn: true))")); exit(0)
}
if CommandLine.arguments.contains("curve") {
  // Read only: every change of the logo's level for 12 seconds.
  // "curve new" runs this build's Breathe itself instead of watching the app.
  let e = Engine(logo), own = CommandLine.arguments.contains("new")
  if own { e.run(.steady(0.88)); sleep(1); e.run(.loop(Patterns.steps(.breathe, level: 0.88)!)); usleep(800_000) }
  let s = Date(); var last = -1.0
  while Date().timeIntervalSince(s) < 12 { let f = logo.factor ?? 0
    if f != last { print(String(format: "%.3f %.4f", Date().timeIntervalSince(s), f)); last = f }; usleep(3000) }
  if own { _ = e.finish(turnOn: true) }
  exit(0)
}
if CommandLine.arguments.contains("trace") {
  let stop = Date() + 14; var last = ""
  while Date() < stop {
    let s = String(format: "factor %.1f kbd %.2f state ", logo.factor ?? -1, duty("kbd-backlight")) + "asleep=\(CGDisplayIsAsleep(CGMainDisplayID()))"
    if s != last { print(String(format: "%.2f", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000)), s); last = s }
    usleep(15000) }
  exit(0)
}
if CommandLine.arguments.contains("sleepprobe") {
  // What the logo does with a held level while the display is asleep.
  func sh(_ a: [String]) { let p = Process(); p.executableURL = URL(fileURLWithPath: a[0]); p.arguments = Array(a.dropFirst()); try? p.run(); p.waitUntilExit() }
  func say(_ s: String) { line("asleep=\(CGDisplayIsAsleep(CGMainDisplayID())) \(s)") }
  let f = Fader(logo); f.move(to: 0.5, over: 0.3); say("held")
  sh(["/usr/bin/pmset", "displaysleepnow"]); sleep(3); say("slept, still held")
  logo.setFadeDuration(0.3); logo.setState(.blank); usleep(800_000); say("blank")
  logo.setFadeDuration(0); logo.setState(.unblank)
  for i in 1...4 { usleep(500_000); say("unblank +\(Double(i) / 2)s") }
  sh(["/usr/bin/caffeinate", "-u", "-t", "2"]); for _ in 0..<3 { say("woken"); usleep(700_000) }
  f.wake(); print("handed back:", f.handBack()); say("end"); exit(0)
}
let e = Engine(logo)
for l in [0.5, 0.2, 0.7] { e.run(.steady(l)); Thread.sleep(forTimeInterval: 0.9); line("level \(l)") }
for m in [Mode.breathe, .pulse, .heartbeat] {
  e.run(.loop(Patterns.steps(m, level: 1)!)); var lo = 1.0, hi = 0.0, kb = 1.0; let end = Date() + (m == .breathe ? 6 : 4)
  while Date() < end { let f = logo.factor ?? 0; lo = min(lo, f); hi = max(hi, f); kb = min(kb, duty("kbd-backlight")); usleep(5000) }
  print("\(m)", String(format: "low %.2f high %.2f, dimmest keyboard %.3f", lo, hi, kb)) }
e.run(.off); Thread.sleep(forTimeInterval: 0.5); line("off")
print("restored:", e.finish(turnOn: true)); Thread.sleep(forTimeInterval: 0.5); line("end")
