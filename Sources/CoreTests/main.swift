import Foundation
import LogoCore

var failures = 0, checks = 0
func check(_ ok: Bool, _ what: String) { checks += 1; if !ok { failures += 1; print("FAIL: \(what)") } }
func near(_ a: Double, _ b: Double, _ tol: Double, _ what: String) { check(abs(a - b) <= tol, "\(what): \(a) vs \(b)") }

final class FakeTime: TimeSource { var now = 0.0; func sleep(_ s: Double) { now += max(s, 0.0001) } }
/// Behaves like the real service: ignores repeated states, fades on the spring curve.
final class FakeLogo: LogoDevice {
  let t: FakeTime; var on = true, dur = 0.0, st = LogicalState.unblank, from = 1.0, began = 0.0, len = 0.3
  var keyboardLit = true, dead = false
  init(_ t: FakeTime) { self.t = t }
  var isOn: Bool? { on }
  // As measured on the real one: display sleep only changes where the fade is heading,
  // with the duration set at that moment, and state writes meanwhile move nothing.
  var displayAsleep = false, end = 1.0
  // A closed lid makes the logo's target dark until the service is told otherwise.
  var lidDark = false
  func closeLid() { retarget { lidDark = true }; keyboardLit = false }
  func lightDespiteLid() { retarget { lidDark = false }; keyboardLit = false }
  func followLid() { retarget { lidDark = true } }
  func sleepDisplay(_ a: Bool) { retarget { displayAsleep = a }; keyboardLit = !a; if !a { setState(.unblank) } }
  func retarget(_ change: () -> Void) {
    let f = factor!; change(); let e = st == .unblank && !displayAsleep && !lidDark ? 1.0 : 0.0
    if e != end { from = f; end = e; began = t.now; len = dur == 0 ? 0.3 : dur }
  }
  var factor: Double? {
    if dead { return from }
    let p = (t.now - began) >= len ? 1 : FadeCurve.progress((t.now - began) / len)
    return from + (end - from) * p }
  func setOn(_ o: Bool) { on = o }
  func setFadeDuration(_ s: Double) { dur = s }
  func setState(_ s: LogicalState) {
    guard s != st else { return }
    retarget { st = s }; keyboardLit = s == .unblank }
  func setKeyboard(lit: Bool) { keyboardLit = lit }
}
func make() -> (FakeTime, FakeLogo, Fader) { let t = FakeTime(); let l = FakeLogo(t); return (t, l, Fader(l, time: t)) }

// Levels are reached, on time, and stay put
do {
  let (t, l, f) = make()
  for target in [0.5, 0.2, 0.8, 0.3, 0.0, 0.6, 1.0, 0.1] {
    let s = t.now
    check(f.move(to: target, over: 0.5), "reaches \(target)")
    near(l.factor!, target, 0.03, "level"); check(t.now - s < 0.75, "on time \(target): \(t.now - s)")
    let v = l.factor!; t.now += 600; near(l.factor!, v, 0.011, "holds \(target)")
    check(l.keyboardLit, "keyboard stays lit")
  }
}
// Handing back works from every situation, including the one the lid test got wrong
for start in [1.0, 0.27, 0.0, 0.9] { for forget in [false, true] {
  let (t, l, f) = make(); f.move(to: start, over: 0.3); if forget { f.wake() }
  check(f.handBack(), "hands back from \(start)")
  t.now += 5; near(l.factor!, 1, 0.01, "fully lit"); check(l.dur == 0 && l.st == .unblank && l.keyboardLit, "normal settings")
} }
do { let (t, l, _) = make(); let a = Fader(l, time: t); a.move(to: 0.3, over: 0.2)
  check(Fader(l, time: t).handBack(), "a new process can hand back after a crash"); near(l.factor!, 1, 0.01, "crash restore") }
do { let (_, l, f) = make(); l.from = 0.3; l.dead = true; check(!f.handBack(), "reports a failed restore"); check(!f.move(to: 0.8, over: 0.2), "reports a failed move") }
do { let (t, l, f) = make(); check(!f.move(to: 0, over: 2, cancelled: { t.now > 0.5 }), "cancels")
  let v = l.factor!; t.now += 60; near(l.factor!, v, 0.001, "cancel stops the fade") }

// Display sleep: the logo must go dark from any level, and come back
for start in [0.5, 0.05, 1.0] { for first in [0.0, 1.0] {
  let (t, l, f) = make(); f.move(to: first, over: 0.3); f.move(to: start, over: 0.3)
  t.now += 100; l.sleepDisplay(true); t.now += 1
  near(l.factor!, 0, 0.01, "dark asleep from \(first) to \(start)"); check(!l.keyboardLit, "keyboard dark asleep")
  l.sleepDisplay(false); f.wake(); check(f.move(to: start, over: 0.3), "returns to \(start) after waking"); near(l.factor!, start, 0.03, "level after waking")
} }

// macOS sends its own "light up" shortly after a wake, in the middle of our fades
for (from, to, at) in [(1.0, 0.0, 0.3), (1.0, 0.0, 0.7), (0.9, 0.3, 0.1), (0.2, 0.8, 0.2), (0.0, 1.0, 0.2)] {
  let (t, l, f) = make(); f.move(to: from, over: 0.3); let s = t.now; var sent = false
  check(f.move(to: to, over: 0.9, cancelled: { if !sent, t.now - s > at { sent = true; l.setState(.unblank) }; return false }), "gets to \(to) despite macOS")
  near(l.factor!, to, 0.04, "level despite macOS"); check(t.now - s < 2.2, "without a long wait: \(t.now - s)")
}

// Told late, after the display is already asleep: still dark in the end, from any point of a breath
for at in [0.3, 1.0, 1.8, 2.4] { let (t, l, f) = make(); let s = t.now; var slept = false
  f.asleep = { slept }
  f.move(to: 0.2, over: 2.6, cancelled: { if t.now - s > at { l.sleepDisplay(true); slept = true }; return slept })
  t.now += 0.05; f.leaveForSleep(); t.now += 8; near(l.factor!, 0, 0.02, "dark when told late at \(at)"); check(!l.keyboardLit, "keyboard dark when told late") }

// Effects
for m in [Mode.pulse, .heartbeat] {
  let s = Patterns.steps(m, level: 0.5)!
  check(s.allSatisfy { $0.target >= 0 && $0.target <= 0.5 && $0.seconds > 0 }, "\(m) within level")
  check(s.contains { $0.target == 0.5 } && s.last!.target == 0, "\(m) peaks and rests")
}
for level in [1.0, 0.88, 0.3] {
  let s = Patterns.steps(.breathe, level: level)!, (t, l, f) = make(); f.move(to: level, over: 0.3)
  for _ in 0..<2 { for step in s {
    // Follow the logo closely: it must arrive on time, never go dark, and settle instead of stopping dead
    let from = l.factor!, began = t.now; var seen: [(Double, Double)] = []
    f.move(to: step.target, over: step.seconds, cancelled: { seen.append((t.now, l.factor!)); return false })
    near(l.factor!, step.target, 0.03, "breathe \(level) reaches \(step.target)")
    if abs(step.target - from) > 0.1 { near(t.now - began, step.seconds, 0.6, "breathe \(level) timing to \(step.target)") }
    check(seen.allSatisfy { $0.1 > level * 0.12 }, "breathe \(level) never goes dark")
    // One continuous motion: it speeds up once and slows down once, with no stop-and-go
    if abs(step.target - from) > 0.1 {
      let v = stride(from: began, to: t.now - 0.1, by: 0.05).map { a -> Double in
        let w = seen.filter { $0.0 >= a && $0.0 <= a + 0.1 }; return w.count < 2 ? 0 : abs(w.last!.1 - w[0].1) / (w.last!.0 - w[0].0) }
      let dips = v.indices.dropFirst().dropLast().filter { i in v[i] < v[..<i].max()! * 0.8 && v[i] < v[(i + 1)...].max()! * 0.8 }.count
      check(dips == 0, "breathe \(level) to \(step.target) is stop-and-go: \(dips) dips")
    }
    t.now += step.hold
  } }
}
check(Patterns.steps(.breathe, level: 1)!.allSatisfy { $0.hold == 0 }, "breathe turns around without waiting")
check(Patterns.steps(.steady, level: 1) == nil, "steady has no steps")
near(Patterns.batteryLevel(percent: 100, level: 0.8), 0.8, 1e-9, "full battery"); near(Patterns.batteryLevel(percent: 0, level: 1), 0.1, 1e-9, "empty battery")
check(Patterns.batteryLevel(percent: 80, level: 1) > Patterns.batteryLevel(percent: 40, level: 1), "fuller is brighter")
near(FadeCurve.progress(FadeCurve.time(for: 0.7)), 0.7, 1e-6, "curve inverse")

// Schedule
let day = Schedule(enabled: true, onMinute: 480, offMinute: 1320), night = Schedule(enabled: true, onMinute: 1200, offMinute: 60)
check(!day.isOn(at: 479) && day.isOn(at: 480) && day.isOn(at: 1319) && !day.isOn(at: 1320), "daytime")
check(night.isOn(at: 1200) && night.isOn(at: 0) && !night.isOn(at: 60) && !night.isOn(at: 600), "past midnight")
check(day.change(at: 600, last: true) == nil, "manual switch is left alone")
check(day.change(at: 1320, last: true) == false && day.change(at: 480, last: false) == true, "switches at its times")
check(Schedule(enabled: false, onMinute: 0, offMinute: 1).change(at: 5, last: nil) == nil, "disabled does nothing")

// Music
do { var m = MusicMeter(); check(m.process(rms: 0, dt: 0.02) == 0, "silence is dark")
  check(m.process(rms: 0.3, dt: 0.02) > 0.95, "a beat lights it"); var v = 1.0; for _ in 0..<20 { v = m.process(rms: 0.02, dt: 0.02) }
  check(v < 0.1, "falls after a beat"); check(m.process(rms: .nan, dt: 0.02) == 0, "bad audio is ignored")
  for _ in 0..<1500 { v = m.process(rms: 0.05, dt: 0.02) }; check(v > 0.9, "adapts to quiet music") }

// Engine, in real time on a fake logo
final class RealFake: TimeSource { let t: FakeTime; init(_ t: FakeTime) { self.t = t }
  var now: Double { t.now = ProcessInfo.processInfo.systemUptime; return t.now }
  func sleep(_ s: Double) { Thread.sleep(forTimeInterval: s); _ = now } }
do { let t = FakeTime(); let r = RealFake(t); _ = r.now; let l = FakeLogo(t); let e = Engine(l, time: r)
  e.run(.loop(Patterns.steps(.pulse, level: 1)!)); Thread.sleep(forTimeInterval: 0.6)
  e.run(.steady(0.4)); Thread.sleep(forTimeInterval: 0.8); _ = r.now; near(l.factor!, 0.4, 0.05, "new plan replaces an effect")
  e.run(.off); Thread.sleep(forTimeInterval: 0.1); check(!l.on, "off")
  check(e.finish(), "finish"); check(!l.on, "off survives quitting"); check(e.finish(turnOn: true) && l.on, "restore turns it on") }

for (m, delay) in [(Mode.breathe, 0.7), (.breathe, 3.4), (.pulse, 0.3), (.pulse, 0.9), (.heartbeat, 0.35)] {
  let t = FakeTime(); let r = RealFake(t); _ = r.now; let l = FakeLogo(t); let e = Engine(l, time: r)
  e.run(.loop(Patterns.steps(m, level: 0.8)!)); Thread.sleep(forTimeInterval: delay)
  // macOS tells us just before the display is asleep: dark within about a second
  e.pause(); Thread.sleep(forTimeInterval: 0.05); l.sleepDisplay(true); Thread.sleep(forTimeInterval: 1); _ = r.now
  near(l.factor!, 0, 0.02, "\(m) goes dark asleep"); check(!l.keyboardLit, "\(m) leaves the keyboard dark asleep")
  l.sleepDisplay(false); e.run(.steady(0.5), afterWake: true); Thread.sleep(forTimeInterval: 1); _ = r.now
  near(l.factor!, 0.5, 0.05, "\(m) then wakes"); check(l.keyboardLit, "keyboard lit awake") }

// Charging: breathe until done, then stay lit
do { var c = ChargeWatch()
  check(c.update(plugged: false, charging: false, percent: 50, now: 0) == .unplugged, "on battery")
  check(c.update(plugged: true, charging: false, percent: 50, now: 1) == .charging, "breathes at once when plugged in")
  check(c.update(plugged: true, charging: true, percent: 50, now: 5) == .charging, "charging")
  check(c.update(plugged: true, charging: false, percent: 50, now: 100) == .charging && c.update(plugged: true, charging: false, percent: 50, now: 900) == .charging, "a pause half way isn't done")
  check(c.update(plugged: true, charging: true, percent: 80, now: 1000) == .charging, "charging at 80")
  check(c.update(plugged: true, charging: false, percent: 80, now: 1001) == .charging, "a short gap isn't done")
  check(c.update(plugged: true, charging: false, percent: 80, now: 1030) == .full, "done at a charge limit")
  check(c.update(plugged: true, charging: false, percent: 79, now: 2000) == .full, "still done")
  check(c.update(plugged: true, charging: true, percent: 99, now: 3000) == .charging, "tops up")
  check(c.update(plugged: true, charging: false, percent: 100, now: 3001) == .full, "done at 100 straight away")
  check(c.update(plugged: true, charging: true, percent: 100, now: 3002) == .charging, "still charging at 100")
  check(c.update(plugged: false, charging: false, percent: 100, now: 3003) == .unplugged, "unplugged")
  check(c.update(plugged: true, charging: false, percent: 96, now: 3004) == .charging && c.update(plugged: true, charging: false, percent: 96, now: 3030) == .full, "plugged in nearly full") }
if case .loop(let s)? = ChargeWatch.Phase.charging.plan(level: 0.7) { check(s == Patterns.steps(.breathe, level: 0.7)!, "breathes at the chosen level") } else { check(false, "charging breathes") }
if case .steady(let l)? = ChargeWatch.Phase.full.plan(level: 0.7) { near(l, 0.7, 1e-9, "solid at the chosen level") } else { check(false, "full is solid") }
check(ChargeWatch.Phase.unplugged.plan(level: 1) == nil, "unplugged leaves the mode alone")

// macOS allows a display woken behind a closed lid only 10 seconds. Waking it again and again
// made the logo blink, so after one go it stays dark until something changes.
do { var c = ChargeWatch(); func plug(_ on: Bool, _ t: Double, full: Bool = false) { _ = c.update(plugged: on, charging: on && !full, percent: full ? 100 : 60, now: t) }
  check(!c.lights, "nothing to show on battery"); plug(true, 1); check(c.lights, "lights when plugged in")
  c.displaySlept(lidClosed: false); check(c.lights, "screen off with the lid open changes nothing")
  c.displaySlept(lidClosed: true); check(!c.lights, "gives up behind a closed lid")
  plug(true, 20); check(!c.lights, "doesn't try again while charging"); plug(true, 900, full: true); check(!c.lights && c.phase == .full, "nor when done")
  c.lidOpened(); check(c.lights, "back when the lid opens")
  c.displaySlept(lidClosed: true); plug(false, 1000); check(!c.lights, "unplugged"); plug(true, 1001); check(c.lights, "tries once more when plugged in again") }

// Lid closed while charging
for full in [false, true] {
  let t = FakeTime(); let r = RealFake(t); _ = r.now; let l = FakeLogo(t); let e = Engine(l, time: r)
  let plan = (full ? ChargeWatch.Phase.full : .charging).plan(level: 0.8)!
  e.run(plan); Thread.sleep(forTimeInterval: 1); l.closeLid(); Thread.sleep(forTimeInterval: 0.5)
  e.run(plan, lidClosed: true); var lo = 1.0, hi = 0.0
  Thread.sleep(forTimeInterval: 1.5); for _ in 0..<110 { Thread.sleep(forTimeInterval: 0.05); _ = r.now; lo = min(lo, l.factor!); hi = max(hi, l.factor!) }
  if full { near(lo, 0.8, 0.03, "solid behind a closed lid"); near(hi, 0.8, 0.03, "solid behind a closed lid") }
  else { near(lo, 0.16, 0.05, "breathes out behind a closed lid"); near(hi, 0.8, 0.05, "breathes in behind a closed lid") }
  let done = DispatchSemaphore(value: 0); e.pause(followLid: true) { done.signal() }
  check(done.wait(timeout: .now() + 2) == .success, "says when it let go"); Thread.sleep(forTimeInterval: 0.6); _ = r.now
  near(l.factor!, 0, 0.02, "dark once unplugged with the lid closed")
}
// A second request right after a wake must not lose the wake
do { let t = FakeTime(); let r = RealFake(t); _ = r.now; let l = FakeLogo(t); let e = Engine(l, time: r)
  e.run(.steady(0.5)); Thread.sleep(forTimeInterval: 0.8); e.pause(); l.sleepDisplay(true); Thread.sleep(forTimeInterval: 0.8); l.sleepDisplay(false)
  e.run(.steady(0.5), afterWake: true); e.run(.steady(0.3)); Thread.sleep(forTimeInterval: 1.2); _ = r.now
  near(l.factor!, 0.3, 0.04, "two requests at a wake") }

// A late look can overshoot; a steady level must still end up where it was set
final class Late: TimeSource { let r: RealFake; var late = 6; init(_ r: RealFake) { self.r = r }
  var now: Double { r.now }
  func sleep(_ s: Double) { if late > 0 { late -= 1; r.sleep(max(s, 0.07)) } else { r.sleep(s) } } }
for target in [0.3, 0.5, 0.7] { let t = FakeTime(); let r = RealFake(t); _ = r.now; let l = FakeLogo(t); l.from = 0; l.end = 0; l.st = .blank
  let e = Engine(l, time: Late(r)); e.run(.steady(target)); Thread.sleep(forTimeInterval: 1.8); _ = r.now; near(l.factor!, target, 0.03, "lands on \(target) after a late look") }

print(failures == 0 ? "All \(checks) checks passed" : "\(failures) of \(checks) failed"); exit(failures == 0 ? 0 : 1)
