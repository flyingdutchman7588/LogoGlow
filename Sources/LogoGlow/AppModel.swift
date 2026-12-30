import AppKit
import CoreAudio
import IOKit.ps
import LogoCore
import ServiceManagement

/// Timing notes for debugging, only when started from Terminal with LOGOGLOW_TRACE=1.
let tracing = ProcessInfo.processInfo.environment["LOGOGLOW_TRACE"] != nil
func trace(_ s: String) {
  guard tracing else { return }
  FileHandle.standardError.write(Data(String(format: "%.2f app: %@\n", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000), s).utf8))
}

@MainActor final class AppModel: ObservableObject {
  static let shared = AppModel()
  private let store = UserDefaults.standard
  private let engine: Engine?
  private let audio = SystemAudio()
  private var ready = false, awake = true, percent = 100, audioRunning = false
  private var watch = ChargeWatch(), lidClosed = false
  private let keeper = LidKeeper()
  /// The logo shows the charge instead of the chosen mode.
  private var showsCharge: Bool { chargingGlow && isOn && watch.lights }
  private var timer: Timer?

  @Published var isOn: Bool { didSet { changed() } }
  @Published var level: Double { didSet { changed() } }
  /// Choosing Morse leaves the logo as it was until a message is sent.
  @Published var mode: Mode { didSet {
    if mode == .morse, oldValue != .morse { resting = oldValue }
    if mode != .morse { sending = nil }
    changed() } }
  private var resting = Mode.steady
  private var shown: Mode { mode == .morse ? resting : mode }
  // The message stays in memory only, never in the settings.
  @Published var draft = ""
  @Published var repeats = false
  @Published private(set) var sending: Morse?
  @Published private(set) var letter: Int?
  @Published var chargingGlow: Bool { didSet { if chargingGlow != oldValue { changed() } } }
  @Published var schedule: Schedule { didSet { save(); if schedule != oldValue { checkSchedule(edited: true) } } }
  @Published var launchAtLogin: Bool { didSet { if ready, launchAtLogin != oldValue { setLogin() } } }
  @Published var message = ""
  var available: Bool { engine != nil }

  private init() {
    store.register(defaults: ["isOn": true, "level": 1.0, "chargingGlow": true, "onMinute": 480, "offMinute": 1320])
    let logo = SystemLogo()
    engine = logo.map { Engine(tracing ? TracingLogo($0, log: trace) : $0) }
    // The logo's own setting wins over a saved one, in case it was changed elsewhere.
    isOn = logo?.isOn ?? store.bool(forKey: "isOn")
    level = min(1, max(0.05, store.double(forKey: "level")))
    mode = Mode(rawValue: store.string(forKey: "mode") ?? "") ?? .steady
    resting = Mode(rawValue: store.string(forKey: "resting") ?? "") ?? .steady
    if resting == .morse { resting = .steady }
    chargingGlow = store.bool(forKey: "chargingGlow")
    schedule = Schedule(enabled: store.bool(forKey: "schedule"), onMinute: store.integer(forKey: "onMinute"), offMinute: store.integer(forKey: "offMinute"))
    launchAtLogin = SMAppService.mainApp.status == .enabled
    if engine == nil { message = "This Mac or macOS version doesn't offer the logo controls." }
  }
  func start() {
    guard engine != nil else { return }
    Guard.launch(); ready = true
    awake = CGDisplayIsAsleep(CGMainDisplayID()) == 0
    if !awake { engine?.pause() }
    lidClosed = Lid.isClosed
    Lid.observe { MainActor.assumeIsolated { AppModel.shared.lidMoved() } }
    readPower(); apply(); checkSchedule()
    timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in MainActor.assumeIsolated { AppModel.shared.tick() } }
    timer?.tolerance = 3
    let ws = NSWorkspace.shared.notificationCenter
    for (name, up) in [(NSWorkspace.screensDidSleepNotification, false), (NSWorkspace.screensDidWakeNotification, true)] {
      ws.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { AppModel.shared.display(awake: up) } }
    }
    NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { _ in
      MainActor.assumeIsolated { AppModel.shared.apply() } }
    if let source = IOPSNotificationCreateRunLoopSource({ _ in MainActor.assumeIsolated { AppModel.shared.powerChanged() } }, nil)?.takeRetainedValue() {
      CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main) { _, _ in
      MainActor.assumeIsolated { let m = AppModel.shared; if m.audioRunning { m.audioRunning = false; m.apply() } } }
  }
  func quit() {
    ready = false; audio.stop()
    _ = engine?.finish(followLid: lidClosed)
    keeper.release()
    Guard.dismiss()
  }
  func restoreDefaults() {
    guard let engine else { return }
    ready = false; sending = nil
    isOn = true; level = 1; mode = .steady; schedule.enabled = false; chargingGlow = false
    keeper.release(); keeper.keepDisplay(false)
    audio.stop(); audioRunning = false
    message = engine.finish(turnOn: true, followLid: lidClosed) ? "Back to Apple's defaults." : "The logo didn't respond. Restarting the Mac should reset it."
    ready = true; save()
  }

  private func changed() { save(); apply() }
  private func save() {
    guard ready else { return }
    store.set(isOn, forKey: "isOn"); store.set(level, forKey: "level"); store.set(mode.rawValue, forKey: "mode"); store.set(resting.rawValue, forKey: "resting")
    store.set(chargingGlow, forKey: "chargingGlow"); store.set(schedule.enabled, forKey: "schedule")
    store.set(schedule.onMinute, forKey: "onMinute"); store.set(schedule.offMinute, forKey: "offMinute")
  }
  private func apply(afterWake: Bool = false) {
    guard ready, let engine else { return }
    if !isOn || !awake { sending = nil }
    let alone = lidClosed && !Lid.hasExternalDisplay
    keeper.keepDisplay(sending != nil || showsCharge && alone)  // the logo is dark when the display sleeps
    if showsCharge { keeper.hold(); if alone && !awake { keeper.wakeDisplay() } }
    else if keeper.holding {
      if lidClosed {  // darken the logo first, then let the Mac sleep
        engine.pause(followLid: true) { DispatchQueue.main.async { MainActor.assumeIsolated {
          let m = AppModel.shared; if !m.showsCharge { m.keeper.release() } } } }
        return
      }
      keeper.release(); keeper.keepDisplay(sending != nil)
    }
    guard awake else { return }
    if let m = sending {
      // Other changes meanwhile, such as the charger, don't start the message again.
      if m == playing, !afterWake { return }
      playing = m; letter = nil; audio.stop(); audioRunning = false; message = ""
      turn += 1; let mine = turn
      engine.run(.message(m, level: level, repeats: repeats) { i in
        DispatchQueue.main.async { MainActor.assumeIsolated { AppModel.shared.sent(i, mine) } }
      }, afterWake: afterWake || lidClosed, lidClosed: lidClosed && showsCharge)
      return
    }
    playing = nil; letter = nil
    let saving = ProcessInfo.processInfo.isLowPowerModeEnabled
    let wantsAudio = isOn && shown == .music && !saving && !showsCharge
    if wantsAudio != audioRunning {
      if wantsAudio { audioRunning = audio.start() } else { audio.stop(); audioRunning = false }
    }
    message = showsCharge ? "" : saving && Patterns.steps(shown, level: 1) != nil || saving && shown == .music ? "Effects are paused in Low Power Mode."
      : wantsAudio && !audioRunning ? "macOS didn't allow listening to system audio. Check Privacy & Security > Screen & System Audio Recording." : ""
    let plan: Plan
    if !isOn { plan = .off }
    else if showsCharge, let p = watch.phase.plan(level: level) { plan = p }
    else if shown == .battery { plan = .steady(Patterns.batteryLevel(percent: percent, level: level)) }
    else if audioRunning { let a = audio; plan = .follow(max: level, loudness: { a.loudness }) }
    else if !saving, let steps = Patterns.steps(shown, level: level) { plan = .loop(steps) }
    else { plan = .steady(level) }
    trace("apply \(plan)")
    engine.run(plan, afterWake: afterWake || lidClosed, lidClosed: lidClosed && showsCharge)
  }
  private var playing: Morse?, turn = 0
  func send() {
    let m = Morse(draft)
    guard isOn, awake, !m.flashes.isEmpty else { return }
    playing = nil; sending = m; apply()
    if !m.skipped.isEmpty { message = "Left out, as Morse doesn't have it: \(m.skipped)" }
  }
  func stopSending() { sending = nil; apply() }
  private func sent(_ place: Int?, _ mine: Int) {
    guard mine == turn, sending != nil else { return }
    if let place { letter = place } else { stopSending() }
  }
  private func display(awake up: Bool) {
    trace("display \(up ? "woke" : "slept")")
    awake = up
    lidClosed = Lid.isClosed; if !lidClosed { watch.lidOpened() }
    if up {
      readPower(); keeper.renew()
      // Waking the display can unlock the Mac, if the password isn't asked for straight away.
      if lidClosed, showsCharge, !Lid.hasExternalDisplay { Lid.lockScreen() }
      apply(afterWake: true); checkSchedule()
    } else {
      audio.stop(); audioRunning = false; engine?.pause(); sending = nil; keeper.keepDisplay(false)
      if showsCharge { watch.displaySlept(lidClosed: lidClosed && !Lid.hasExternalDisplay); if !showsCharge { apply() } }
    }
  }
  private func lidMoved() {
    let closed = Lid.isClosed
    guard ready, closed != lidClosed else { return }
    trace("lid \(closed ? "closed" : "opened")")
    lidClosed = closed; if !closed { watch.lidOpened() }
    if closed, !keeper.holding { return }  // the Mac goes to sleep as usual
    if closed, showsCharge, !Lid.hasExternalDisplay { Lid.lockScreen() }
    apply(afterWake: true)
  }
  private func tick() { lidMoved(); powerChanged(); checkSchedule() }
  private func checkSchedule(edited: Bool = false) {
    guard ready, awake else { return }
    guard schedule.enabled else { store.removeObject(forKey: "lastScheduled"); return }
    let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
    let last = edited ? nil : store.object(forKey: "lastScheduled") as? Bool
    if let on = schedule.change(at: c.hour! * 60 + c.minute!, last: last) {
      store.set(on, forKey: "lastScheduled"); if on != isOn { isOn = on }
    }
  }
  private func readPower() {
    guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
          let d = list.compactMap({ IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }).first(where: { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }) else { return }
    percent = d[kIOPSCurrentCapacityKey] as? Int ?? percent
    let plugged = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue, charging = d[kIOPSIsChargingKey] as? Bool ?? false
    let before = watch.phase
    let phase = watch.update(plugged: plugged, charging: charging, percent: percent, now: ProcessInfo.processInfo.systemUptime)
    if phase != before { trace("power \(phase) at \(percent)%") }
  }
  private func powerChanged() {
    let before = percent, phase = watch.phase; readPower()
    if phase != watch.phase && chargingGlow || shown == .battery && before != percent && !showsCharge { apply() }
  }
  private func setLogin() {
    do { if launchAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } }
    catch { message = "Launch at login: \(error.localizedDescription)"; launchAtLogin = SMAppService.mainApp.status == .enabled }
  }
}
