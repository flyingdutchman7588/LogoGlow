import Foundation

public enum LogicalState: Int, Sendable { case blank = 1, unblank = 2 }

/// The few things macOS's brightness service lets us do to the logo.
public protocol LogoDevice: AnyObject {
  var isOn: Bool? { get }
  var factor: Double? { get }
  func setOn(_ on: Bool)
  func setFadeDuration(_ seconds: Double)
  func setState(_ state: LogicalState)
  /// The keyboard light follows blank too; this sets it on its own.
  func setKeyboard(lit: Bool)
  /// macOS darkens the logo when the lid closes. The first lights it anyway, keeping the
  /// keyboard dark; the second goes back to normal.
  func lightDespiteLid()
  func followLid()
}
public protocol TimeSource: AnyObject {
  var now: Double { get }
  func sleep(_ seconds: Double)
}
public final class SystemTime: TimeSource {
  public init() {}
  public var now: Double { ProcessInfo.processInfo.systemUptime }
  public func sleep(_ s: Double) { Thread.sleep(forTimeInterval: s) }
}

/// Holds the logo at any level by freezing one of macOS's own fades part way.
/// Not thread safe: use from one queue.
public final class Fader {
  static let frozen = 1e9
  let device: LogoDevice, time: TimeSource
  var state: LogicalState?
  public var asleep: () -> Bool = { false }
  public init(_ device: LogoDevice, time: TimeSource = SystemTime()) { self.device = device; self.time = time }

  /// Call when the display wakes: macOS may have changed the state itself.
  public func wake() { state = nil; device.setKeyboard(lit: true) }

  /// Don't assume which state macOS is in.
  func forget() { state = nil }

  private func write(_ s: LogicalState) {
    device.setState(s); state = s
    if s == .blank { device.setKeyboard(lit: true) }
  }
  /// Stop any fade where it is. Always ends in unblank with macOS's own duration back in
  /// place: the frozen fade keeps its speed, but macOS can still darken the logo for sleep.
  /// Both states are written, as macOS may have changed the state behind our back.
  public func hold() {
    if asleep() { return }  // macOS is darkening it; freezing now would keep it lit
    device.setFadeDuration(Self.frozen)
    write(.blank); write(.unblank)
    device.setFadeDuration(0)
  }
  private func start(toward s: LogicalState, seconds: Double) {
    // Writing the current state is ignored, so get onto the other one first.
    if state == nil { hold() }
    if state == s { device.setFadeDuration(Self.frozen); write(s == .blank ? .unblank : .blank) }
    // A fade keeps the duration it started with, so reset it at once: if the display
    // sleeps mid-fade, macOS then darkens the logo at its normal speed.
    device.setFadeDuration(seconds); write(s); device.setFadeDuration(0)
  }
  /// For display sleep: touch nothing that would light the logo or the keyboard again.
  public func leaveForSleep() {
    // Usually there's a moment before the display is really asleep. Stopping a slow fade now
    // lets macOS darken the logo at its own speed; once asleep, these change nothing.
    device.setFadeDuration(Self.frozen)
    device.setState(.blank); device.setState(.unblank)
    device.setFadeDuration(0)
    time.sleep(0.25)
    device.setFadeDuration(0)
    device.setState(.unblank); device.setKeyboard(lit: false)
    state = nil
  }
  /// Returns false if cancelled or if the logo didn't get there.
  @discardableResult
  public func move(to wanted: Double, over wantedSeconds: Double, cancelled: () -> Bool = { false }) -> Bool {
    for _ in 0..<3 {
      switch attempt(wanted, wantedSeconds, cancelled) {
      case .reached: return true
      case .failed: return false
      case .overridden: continue
      }
    }
    return false
  }
  private enum Outcome { case reached, failed, overridden }
  private func attempt(_ wanted: Double, _ wantedSeconds: Double, _ cancelled: () -> Bool) -> Outcome {
    guard !asleep(), let from = device.factor else { return .failed }
    let target = min(1, max(0, wanted)), atEnd = target <= 0.005 || target >= 0.995
    if abs(target - from) < 0.01 { if !atEnd { hold() }; return .reached }
    let up = target > from, end = up ? 1.0 : 0.0
    let share = (target - from) / (end - from)
    let direction: LogicalState = up ? .unblank : .blank
    // One uninterrupted fade. Restarting it on the way makes visible steps when the logo is dim.
    let s1 = FadeCurve.time(for: share)
    var length = atEnd ? wantedSeconds : wantedSeconds / s1
    // Display sleep can't speed up a fade that's already heading down, so none may be very long.
    if !up { length = min(length, 8) }
    start(toward: direction, seconds: length)
    let deadline = time.now + (atEnd ? length : length * s1) + 1.5
    var best = from
    while true {
      if cancelled() { hold(); return .failed }
      guard let f = device.factor else { hold(); return .failed }
      if atEnd ? abs(f - end) < 0.01 : (up ? f >= target - 0.01 : f <= target + 0.01) { break }
      // Going the wrong way: macOS lit the logo itself, so start over from here.
      if up ? f < best - 0.05 : f > best + 0.05 { hold(); return .overridden }
      best = up ? max(best, f) : min(best, f)
      if time.now > deadline { hold(); return .failed }
      time.sleep(0.008)
    }
    if !atEnd { hold() }
    return .reached
  }
  /// Fully lit with macOS's own fade timing. Checks that it really happened.
  @discardableResult
  public func handBack() -> Bool {
    start(toward: .unblank, seconds: 0.3)
    let deadline = time.now + 3
    while (device.factor ?? 0) < 0.99, time.now < deadline { time.sleep(0.02) }
    device.setFadeDuration(0)
    return (device.factor ?? 0) >= 0.99
  }
}
