import Foundation

public enum Mode: String, CaseIterable, Sendable {
  case steady, breathe, pulse, heartbeat, battery, music, morse
  public var title: String { rawValue.capitalized }
}

/// Fade to `target` over `seconds`, then stay there for `hold`.
public struct Step: Equatable, Sendable {
  public var target, seconds, hold: Double
  public init(_ target: Double, _ seconds: Double, hold: Double = 0) {
    self.target = target; self.seconds = seconds; self.hold = hold
  }
}

public enum Patterns {
  /// The repeating steps of an effect that peaks at `level`, or nil if the mode isn't one.
  public static func steps(_ mode: Mode, level: Double) -> [Step]? {
    switch mode {
    case .breathe:  // swells between bright and dim, never dark
      return [Step(level, 2.4), Step(level * 0.2, 2.6)]
    case .pulse: return [Step(level, 0.5), Step(0, 0.9, hold: 0.3)]
    case .heartbeat:
      return [Step(level, 0.14), Step(level * 0.35, 0.16), Step(level, 0.14), Step(0, 0.5, hold: 0.6)]
    case .steady, .battery, .music, .morse: return nil
    }
  }
  /// Fuller battery, brighter logo. Never fully dark, so it can't be mistaken for off.
  public static func batteryLevel(percent: Int, level: Double) -> Double {
    level * (0.1 + 0.9 * Double(min(100, max(0, percent))) / 100)
  }
}

/// Tells charging from done, from what macOS says about the battery.
public struct ChargeWatch: Sendable {
  public enum Phase: Sendable { case unplugged, charging, full
    /// What the logo shows, or nil to leave it to the chosen mode.
    public func plan(level: Double) -> Plan? {
      switch self {
      case .unplugged: return nil
      case .charging: return .loop(Patterns.steps(.breathe, level: level)!)
      case .full: return .steady(level)
      }
    }
  }
  public private(set) var phase = Phase.unplugged
  private var idleSince: Double?, gaveUp = false
  public init() {}
  /// Whether the logo shows the charge now.
  public var lights: Bool { phase != .unplugged && !gaveUp }
  /// macOS lets a display woken behind a closed lid stay on for only 10 seconds, so waking it
  /// again each time would make the logo blink. It stays dark until the lid opens or the
  /// charger is connected anew.
  public mutating func displaySlept(lidClosed: Bool) { if lidClosed { gaveUp = true } }
  public mutating func lidOpened() { gaveUp = false }
  /// Done means not charging for a while and at least near 80%, where a charge limit stops.
  /// Below that it's only a pause (a hot battery, a weak charger). Charging also takes a few
  /// seconds to start after plugging in.
  public mutating func update(plugged: Bool, charging: Bool, percent: Int, now: Double) -> Phase {
    if !plugged { phase = .unplugged; idleSince = nil; gaveUp = false }
    else if charging { phase = .charging; idleSince = nil }
    else {
      if phase == .unplugged { phase = .charging }
      let since = idleSince ?? now; idleSince = since
      if percent >= 100 || (percent >= 78 && now - since >= 20) { phase = .full }
    }
    return phase
  }
}

/// The curve macOS fades the logo with (critically damped spring).
public enum FadeCurve {
  static let k = 6.51
  public static func progress(_ s: Double) -> Double { s <= 0 ? 0 : 1 - (1 + k * s) * exp(-k * s) }
  /// The share of the duration after which `p` of the way is covered.
  public static func time(for p: Double) -> Double {
    var lo = 0.0, hi = 1.0
    for _ in 0..<40 { let mid = (lo + hi) / 2; if progress(mid) < p { lo = mid } else { hi = mid } }
    return hi
  }
}

public struct Schedule: Equatable, Sendable {
  public var enabled: Bool, onMinute: Int, offMinute: Int
  public init(enabled: Bool, onMinute: Int, offMinute: Int) {
    self.enabled = enabled; self.onMinute = onMinute; self.offMinute = offMinute
  }
  public func isOn(at minute: Int) -> Bool {
    if onMinute == offMinute { return true }
    return onMinute < offMinute ? (minute >= onMinute && minute < offMinute)
                                : (minute >= onMinute || minute < offMinute)
  }
  /// What to switch to, only when a scheduled time has passed since `last`.
  /// A manual switch in between is therefore left alone.
  public func change(at minute: Int, last: Bool?) -> Bool? {
    guard enabled else { return nil }
    let now = isOn(at: minute)
    return now == last ? nil : now
  }
}

/// Turns raw loudness into 0...1, adapting to how loud the music is overall.
public struct MusicMeter: Sendable {
  var envelope = 0.0, loudest = 0.02
  public init() {}
  public mutating func process(rms: Double, dt: Double) -> Double {
    guard rms.isFinite else { return 0 }
    loudest = max(rms, 0.02, loudest * exp(-dt / 8))
    envelope = max(rms, envelope * exp(-dt / 0.08))
    if envelope < 0.001 { return 0 }
    return min(1, pow(envelope / loudest, 1.6))
  }
}
