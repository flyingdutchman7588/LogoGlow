import Foundation

public enum Plan: Sendable {
  case off
  case steady(Double)
  case loop([Step])
  case follow(max: Double, loudness: @Sendable () -> Double)
}

/// Passes every command through and reports it, for debugging.
public final class TracingLogo: LogoDevice {
  let inner: LogoDevice, log: (String) -> Void
  private var lastRead = 0.0
  public init(_ inner: LogoDevice, log: @escaping (String) -> Void) { self.inner = inner; self.log = log }
  public var isOn: Bool? { inner.isOn }
  public var factor: Double? {
    let now = ProcessInfo.processInfo.systemUptime, f = inner.factor
    if now - lastRead > 0.1 { log(String(format: "read %.2f after a gap of %.2fs", f ?? -1, now - lastRead)) }
    lastRead = now; return f }
  public func setOn(_ on: Bool) { log("on \(on)"); inner.setOn(on) }
  public func setFadeDuration(_ s: Double) { log("duration \(s)"); inner.setFadeDuration(s) }
  public func setState(_ s: LogicalState) { log("\(s)"); inner.setState(s) }
  public func setKeyboard(lit: Bool) { log("keyboard \(lit)"); inner.setKeyboard(lit: lit) }
  public func lightDespiteLid() { log("light despite lid"); inner.lightDespiteLid() }
  public func followLid() { log("follow lid"); inner.followLid() }
}

/// Runs one plan at a time in the background. A new plan interrupts the old one.
public final class Engine: @unchecked Sendable {
  private let queue = DispatchQueue(label: "logoglow.engine", qos: .userInteractive)
  private let device: LogoDevice, fader: Fader, time: TimeSource
  private let lock = NSLock()
  private var generation = 0, asleep = false, woke = false
  public init(_ device: LogoDevice, time: TimeSource = SystemTime()) {
    self.device = device; self.time = time; fader = Fader(device, time: time)
    fader.asleep = { [unowned self] in lock.lock(); defer { lock.unlock() }; return asleep }
  }
  private func next() -> Int { lock.lock(); defer { lock.unlock() }; generation += 1; return generation }
  private func stale(_ g: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return g != generation }

  /// `lidClosed`: light the logo although the lid is closed.
  public func run(_ plan: Plan, afterWake: Bool = false, lidClosed: Bool = false) {
    lock.lock(); generation += 1; let g = generation; if afterWake { woke = true }; lock.unlock()
    queue.async { [self] in
      guard !stale(g) else { return }
      // Checked together, so a new sleep arriving right now isn't undone, and a wake isn't
      // lost when a newer request replaced the one that brought it.
      lock.lock(); let current = g == generation, wake = current && woke; if wake { woke = false; asleep = false }; lock.unlock()
      guard current else { return }
      if wake { fader.wake() }
      if lidClosed { device.lightDespiteLid(); fader.forget() }
      if case .off = plan { if device.isOn != false { device.setOn(false) }; return }
      if device.isOn != true { device.setOn(true) }
      switch plan {
      case .off: break
      case .steady(let level):
        if level >= 0.995 {
          if fader.move(to: 1, over: 0.25, cancelled: { self.stale(g) }) { fader.handBack() }
        } else {
          // Look again after settling: a fast fade can carry the logo a little past the level.
          for _ in 0..<4 {
            fader.move(to: level, over: 0.25, cancelled: { self.stale(g) })
            guard wait(0.15, g), let f = device.factor, abs(f - level) > 0.025 else { return }
          }
        }
      case .loop(let steps):
        while !stale(g) { guard play(steps, g) else { return } }
      case .follow(let top, let loudness): follow(top, loudness, g)
      }
    }
  }
  /// The display is going to sleep: stop, and let macOS darken the logo. Doesn't wait,
  /// so the app keeps up with the display's notifications.
  /// `followLid`: also stop lighting it behind a closed lid.
  public func pause(followLid: Bool = false, done: (@Sendable () -> Void)? = nil) {
    lock.lock(); asleep = true; woke = false; generation += 1; lock.unlock()
    queue.async { [self] in fader.leaveForSleep(); if followLid { device.followLid() }; done?() }
  }
  /// Stops everything and gives the logo back to macOS. Returns whether that worked.
  public func finish(turnOn: Bool = false, followLid: Bool = false) -> Bool {
    _ = next()
    return queue.sync {
      defer { if followLid { device.followLid() } }
      if turnOn { device.setOn(true) }
      if fader.asleep() { return true }  // already handed over; it lights normally at the next wake
      let faded = fader.handBack()
      return faded && (!turnOn || device.isOn == true)
    }
  }
  private func play(_ steps: [Step], _ g: Int) -> Bool {
    for s in steps {
      fader.move(to: s.target, over: s.seconds, cancelled: { self.stale(g) })
      if s.hold > 0 || device.factor == nil || fader.asleep() { if !wait(s.hold, g) { return false } }
      if stale(g) { return false }
    }
    return !stale(g)
  }
  private func wait(_ seconds: Double, _ g: Int) -> Bool {
    let end = time.now + max(seconds, 0.01)
    while time.now < end { if stale(g) { return false }; time.sleep(min(0.02, max(0.001, end - time.now))) }
    return !stale(g)
  }
  private func follow(_ top: Double, _ loudness: () -> Double, _ g: Int) {
    while !stale(g) {
      let now = device.factor ?? 0, want = loudness() * top
      if want > now + 0.08 { fader.move(to: want, over: 0.06, cancelled: { self.stale(g) }) }
      else if want < now - 0.08 || (want < 0.01 && now > 0.01) {
        fader.move(to: want < 0.05 ? 0 : want, over: 0.18,
                   cancelled: { self.stale(g) || loudness() * top > (self.device.factor ?? 0) + 0.15 })
      } else { time.sleep(0.02) }
    }
  }
}
