import CoreGraphics
import Foundation
import IOKit
import IOKit.pwr_mgt

/// The lid, and keeping the Mac awake behind it. Needs no admin rights.
enum Lid {
  private static func withRoot<T>(_ body: (io_service_t) -> T?) -> T? {
    let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard root != IO_OBJECT_NULL else { return nil }
    defer { IOObjectRelease(root) }
    return body(root)
  }
  static var isClosed: Bool {
    withRoot { IORegistryEntryCreateCFProperty($0, "AppleClamshellState" as CFString, nil, 0)?.takeRetainedValue() as? Bool } ?? false
  }
  static var hasExternalDisplay: Bool {
    var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
    CGGetOnlineDisplayList(16, &ids, &n)
    return ids.prefix(Int(n)).contains { CGDisplayIsBuiltin($0) == 0 }
  }
  /// Whether closing the lid puts the Mac to sleep. macOS keeps this after the app is gone.
  @discardableResult static func setSleeps(_ sleeps: Bool) -> Bool {
    withRoot { root -> Bool? in
      var c: io_connect_t = 0
      guard IOServiceOpen(root, mach_task_self_, 0, &c) == KERN_SUCCESS else { return false }
      defer { IOServiceClose(c) }
      var off: UInt64 = sleeps ? 0 : 1
      return IOConnectCallScalarMethod(c, UInt32(kPMSetClamshellSleepState), &off, 1, nil, nil) == KERN_SUCCESS
    } ?? false
  }
  /// With an external display macOS itself keeps the Mac awake behind its lid, using the same setting.
  static func restoreSleep() { if !hasExternalDisplay { setSleeps(true) } }

  /// The Mac isn't going to sleep, so it wouldn't ask for the password when the lid opens.
  static func lockScreen() {
    guard let h = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_NOW),
          let f = dlsym(h, "SACLockScreenImmediate") else { trace("can't lock"); return }
    trace("lock: \(unsafeBitCast(f, to: (@convention(c) () -> Int32).self)())")
  }
  private static var port: IONotificationPortRef?, notifier: io_object_t = 0
  private static var changed: () -> Void = {}
  static func observe(_ change: @escaping () -> Void) {
    changed = change; port = IONotificationPortCreate(kIOMainPortDefault)
    IONotificationPortSetDispatchQueue(port, .main)
    _ = withRoot { IOServiceAddInterestNotification(port, $0, kIOGeneralInterest, { _, _, type, _ in
      if type == 0xE003_4100 { Lid.changed() }  // kIOPMMessageClamshellStateChange
    }, nil, &notifier) }
  }
}

/// Keeps the Mac awake while the logo shows the charge, also with the lid closed.
@MainActor final class LidKeeper {
  private var system: [IOPMAssertionID] = [], display: IOPMAssertionID?, timer: Timer?
  private(set) var holding = false

  private func take(_ type: String) -> IOPMAssertionID? {
    var id: IOPMAssertionID = 0
    return IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "LogoGlow shows the charge" as CFString, &id) == kIOReturnSuccess ? id : nil
  }
  func hold() {
    if !holding { holding = true; renew()
      // macOS turns lid sleep back on by itself now and then, such as after a wake.
      timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in Lid.setSleeps(false) }
    }
    Lid.setSleeps(false)
  }
  /// After a wake. Taking these makes macOS look at lid sleep, so the setting comes after.
  func renew() {
    guard holding else { return }
    let old = system
    system = [kIOPMAssertionTypePreventSystemSleep, kIOPMAssertionTypePreventUserIdleSystemSleep].compactMap(take)
    old.forEach { IOPMAssertionRelease($0) }
    Lid.setSleeps(false)
  }
  /// With its display asleep the logo is always dark, so the display stays awake, but only
  /// while the lid is closed.
  func keepDisplay(_ on: Bool) {
    if on, display == nil { display = take(kIOPMAssertionTypePreventUserIdleDisplaySleep) }
    else if !on, let d = display { IOPMAssertionRelease(d); display = nil }
  }
  func wakeDisplay() {
    var id: IOPMAssertionID = 0
    trace("wake display: \(IOPMAssertionDeclareUserActivity("LogoGlow shows the charge" as CFString, kIOPMUserActiveLocal, &id))")
  }
  func release() {
    guard holding else { return }
    holding = false; timer?.invalidate(); timer = nil; keepDisplay(false)
    system.forEach { IOPMAssertionRelease($0) }; system = []
    Lid.restoreSleep()  // with the lid closed, the Mac now goes to sleep
  }
}
