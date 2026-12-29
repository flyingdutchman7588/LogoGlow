import CoreGraphics
import Foundation

@objc private protocol BrightnessAPI {
  @objc(setProperty:forKey:) func setProperty(_ v: Any, forKey k: String) -> Bool
  @objc(setProperty:withKey:andDisplay:) func setProperty(_ v: Any, withKey k: String, andDisplay: UInt64) -> Bool
  @objc(setProperty:withKey:keyboardID:) func setProperty(_ v: Any, withKey k: String, keyboardID: UInt64) -> Bool
}

/// The real logo, through macOS's private brightness service. The only file that touches it.
public final class SystemLogo: LogoDevice {
  private let object: NSObject, api: BrightnessAPI
  private let read = NSSelectorFromString("copyPropertyForKey:")
  private var keyboards: [UInt64] = []
  /// nil when this Mac or macOS version doesn't offer the controls.
  public init?() {
    guard Bundle(path: "/System/Library/PrivateFrameworks/CoreBrightness.framework")?.load() == true,
          let cls = NSClassFromString("BrightnessSystemClient") as? NSObject.Type else { return nil }
    object = cls.init()
    guard object.responds(to: read), object.responds(to: NSSelectorFromString("setProperty:forKey:")) else { return nil }
    api = unsafeBitCast(object, to: BrightnessAPI.self)
    guard isOn != nil, factor != nil else { return nil }
    let ids = NSSelectorFromString("copyKeyboardBacklightIDs")
    if object.responds(to: NSSelectorFromString("setProperty:withKey:keyboardID:")),
       let k = (NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type)?.init(), k.responds(to: ids),
       let list = k.perform(ids)?.takeRetainedValue() as? [NSNumber] { keyboards = list.map(\.uint64Value) }
  }
  public var keyboardCount: Int { keyboards.count }
  private func get(_ key: String) -> Any? { object.perform(read, with: key)?.takeRetainedValue() }
  public var isOn: Bool? { (get("LEBacklightMode") as? NSNumber).map { $0.intValue == 2 } }
  public var factor: Double? { ((get("LEPWMState") as? [String: Any])?["Factor"] as? NSNumber)?.doubleValue }
  public func setOn(_ on: Bool) { _ = api.setProperty(on ? 2 : 0, forKey: "LEBacklightMode") }
  public func setFadeDuration(_ s: Double) { _ = api.setProperty(s, forKey: "LEPWMFactorFadeDuration") }
  public func setState(_ s: LogicalState) { _ = api.setProperty(s.rawValue, forKey: "DisplayLogicalState") }
  public func setKeyboard(lit: Bool) {
    for id in keyboards { _ = api.setProperty(lit ? 2 : 1, withKey: "DisplayLogicalState", keyboardID: id) }
  }
  public func lightDespiteLid() {
    // The service handles the lid first; writing before that would be undone.
    for _ in 0..<50 where (get("CBClamshellState") as? NSNumber)?.boolValue != true { usleep(20_000) }
    _ = api.setProperty(false, forKey: "ClamshellUpdate")
    for id in keyboards { _ = api.setProperty(true, withKey: "ClamshellUpdate", keyboardID: id) }
    // Displays must keep believing it's closed, or True Tone follows the covered light sensor.
    guard object.responds(to: NSSelectorFromString("setProperty:withKey:andDisplay:")) else { return }
    var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
    CGGetOnlineDisplayList(16, &ids, &n)
    for id in ids.prefix(Int(n)) { _ = api.setProperty(true, withKey: "ClamshellUpdate", andDisplay: UInt64(id)) }
  }
  public func followLid() {
    if (get("CBClamshellState") as? NSNumber)?.boolValue == true { _ = api.setProperty(true, forKey: "ClamshellUpdate") }
  }
}
