import AudioToolbox
import CoreAudio
import Foundation
import LogoCore

/// Measures how loud the Mac's sound output is. Only a loudness number is kept; no audio is stored.
final class SystemAudio: @unchecked Sendable {
  private var tap = AudioObjectID(kAudioObjectUnknown), aggregate = AudioObjectID(kAudioObjectUnknown)
  private var proc: AudioDeviceIOProcID?
  private let queue = DispatchQueue(label: "logoglow.audio", qos: .userInteractive)
  private let lock = NSLock()
  private var level = 0.0, updated = 0.0, meter = MusicMeter()

  var loudness: Double {
    lock.lock(); defer { lock.unlock() }
    return ProcessInfo.processInfo.systemUptime - updated > 0.3 ? 0 : level
  }
  static func defaultOutputUID() -> String? {
    var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var dev = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev) == noErr else { return nil }
    addr.mSelector = kAudioDevicePropertyDeviceUID
    var uid: Unmanaged<CFString>?; size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &uid) == noErr else { return nil }
    return uid?.takeRetainedValue() as String?
  }
  /// Returns false if macOS refused. A denied permission can also show up as silence.
  func start() -> Bool {
    stop()
    guard let output = Self.defaultOutputUID() else { return false }
    let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
    description.isPrivate = true; description.muteBehavior = .unmuted; description.name = "LogoGlow loudness"
    guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { stop(); return false }
    let config: [String: Any] = [
      kAudioAggregateDeviceNameKey: "LogoGlow loudness", kAudioAggregateDeviceUIDKey: UUID().uuidString,
      kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceTapAutoStartKey: true,
      kAudioAggregateDeviceMainSubDeviceKey: output,
      kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: output]],
      kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]]]
    guard AudioHardwareCreateAggregateDevice(config as CFDictionary, &aggregate) == noErr else { stop(); return false }
    let made = AudioDeviceCreateIOProcIDWithBlock(&proc, aggregate, queue) { [weak self] _, input, _, _, _ in
      guard let self else { return }
      var sum = 0.0, count = 0
      for b in UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)) {
        guard let data = b.mData else { continue }
        let n = Int(b.mDataByteSize) / MemoryLayout<Float>.size, samples = data.assumingMemoryBound(to: Float.self)
        for i in 0..<n { let v = Double(samples[i]); sum += v * v }
        count += n
      }
      guard count > 0 else { return }
      let now = ProcessInfo.processInfo.systemUptime
      lock.lock(); level = meter.process(rms: (sum / Double(count)).squareRoot(), dt: min(0.2, max(0, now - updated))); updated = now; lock.unlock()
    }
    guard made == noErr, AudioDeviceStart(aggregate, proc) == noErr else { stop(); return false }
    return true
  }
  func stop() {
    if aggregate != kAudioObjectUnknown {
      if let proc { AudioDeviceStop(aggregate, proc); AudioDeviceDestroyIOProcID(aggregate, proc) }
      AudioHardwareDestroyAggregateDevice(aggregate)
    }
    if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
    proc = nil; aggregate = AudioObjectID(kAudioObjectUnknown); tap = AudioObjectID(kAudioObjectUnknown)
    lock.lock(); level = 0; lock.unlock()
  }
}
