import AppKit
import LogoCore
import ServiceManagement
import SwiftUI

if CommandLine.arguments.contains("--guard") { Guard.run() }
if CommandLine.arguments.contains("--unregister-login") { try? SMAppService.mainApp.unregister(); exit(0) }

final class AppDelegate: NSObject, NSApplicationDelegate {
  private var item: NSStatusItem!, popover = NSPopover(), signals: [DispatchSourceSignal] = []
  func applicationDidFinishLaunching(_ n: Notification) {
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = NSImage(systemSymbolName: "laptopcomputer", accessibilityDescription: "LogoGlow")
    item.button?.target = self; item.button?.action = #selector(toggle)
    popover.behavior = .transient
    popover.contentViewController = NSHostingController(rootView: Panel(model: .shared))
    for s in [SIGTERM, SIGINT] {
      signal(s, SIG_IGN)
      let src = DispatchSource.makeSignalSource(signal: s, queue: .main); src.setEventHandler { NSApp.terminate(nil) }; src.resume(); signals.append(src)
    }
    AppModel.shared.start()
  }
  func applicationWillTerminate(_ n: Notification) { AppModel.shared.quit() }
  @objc private func toggle() {
    if popover.isShown { popover.performClose(nil); return }
    guard let b = item.button else { return }
    NSApp.activate(ignoringOtherApps: true); popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
  }
}

/// macOS's own About window. The version comes from the app itself, so it's always the current one.
@MainActor func showAbout() {
  let style = NSMutableParagraphStyle(); style.alignment = .center
  let credits = NSAttributedString(string: "Created by Karthik\nMade with Claude", attributes: [
    .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.labelColor, .paragraphStyle: style])
  var options: [NSApplication.AboutPanelOptionKey: Any] = [.credits: credits, .applicationName: "LogoGlow"]
  if let icon = NSImage(systemSymbolName: "laptopcomputer", accessibilityDescription: "LogoGlow")?
    .withSymbolConfiguration(.init(pointSize: 48, weight: .regular).applying(.init(paletteColors: [.labelColor]))) { options[.applicationIcon] = icon }
  NSApp.activate(ignoringOtherApps: true)
  NSApp.orderFrontStandardAboutPanel(options: options)
}

struct MorseBox: View {
  @ObservedObject var model: AppModel
  private var preview: Morse { Morse(model.draft) }
  /// The letters around the one being sent, which stands out, and its code.
  private func progress(_ m: Morse) -> some View {
    let all = Array(m.text), i = model.letter ?? 0, from = max(0, i - 10), to = min(all.count, i + 11)
    return HStack {
      (Text(String(all[from..<i])).foregroundColor(.secondary) + Text(String(all[i])).bold().foregroundColor(.accentColor) + Text(String(all[(i + 1)..<to]))).lineLimit(1)
      Spacer(); Text(model.letter == nil ? "" : Morse.code(for: all[i])).bold()
    }.font(.system(.body, design: .monospaced))
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if let m = model.sending { progress(m) }
      else { TextField("Message to flash", text: $model.draft).textFieldStyle(.roundedBorder).onSubmit { model.send() } }
      HStack {
        Toggle("Repeat", isOn: $model.repeats).disabled(model.sending != nil)
        Spacer()
        if model.sending == nil, !preview.flashes.isEmpty { Text("\(Int(preview.seconds.rounded())) seconds").font(.caption).foregroundStyle(.secondary) }
        if model.sending == nil { Button("Send") { model.send() }.disabled(preview.flashes.isEmpty) } else { Button("Stop") { model.stopSending() } }
      }
    }
  }
}

struct Panel: View {
  @ObservedObject var model: AppModel
  private func time(_ key: WritableKeyPath<Schedule, Int>) -> Binding<Date> {
    Binding(get: { Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(model.schedule[keyPath: key]) * 60) },
            set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); model.schedule[keyPath: key] = c.hour! * 60 + c.minute! })
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Toggle(isOn: $model.isOn) { Text("Logo light").font(.headline).frame(maxWidth: .infinity, alignment: .leading) }.toggleStyle(.switch)
      HStack { Image(systemName: "sun.min"); Slider(value: $model.level, in: 0.05...1).accessibilityLabel("Brightness"); Image(systemName: "sun.max") }.disabled(!model.isOn)
      Picker("Mode", selection: $model.mode) { ForEach(Mode.allCases, id: \.self) { Text($0.title).tag($0) } }.disabled(!model.isOn)
      if model.mode == .morse { MorseBox(model: model).disabled(!model.isOn) }
      Divider()
      Toggle("Breathe while charging", isOn: $model.chargingGlow)
      if model.chargingGlow { Text("Solid when done. Keeps the Mac awake while plugged in. To use it with the lid closed, plug in first, then close the lid.").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
      Toggle("Daily schedule", isOn: $model.schedule.enabled)
      if model.schedule.enabled {
        HStack { DatePicker("On", selection: time(\.onMinute), displayedComponents: .hourAndMinute); DatePicker("Off", selection: time(\.offMinute), displayedComponents: .hourAndMinute) }
      }
      Toggle("Launch at login", isOn: $model.launchAtLogin)
      if !model.message.isEmpty { Text(model.message).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
      Divider()
      HStack { Button("Restore Apple defaults") { model.restoreDefaults() }; Spacer(); Button("About") { showAbout() }; Button("Quit") { NSApp.terminate(nil) } }
    }.padding(16).frame(width: 300)
  }
}

let app = NSApplication.shared
#if DEBUG
// Draws the About window to a picture without touching the logo.
if let i = CommandLine.arguments.firstIndex(of: "--about-snapshot") { MainActor.assumeIsolated {
  showAbout(); RunLoop.main.run(until: Date() + 0.7)
  let v = NSApp.windows.first { $0.isVisible }!.contentView!, rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
  v.cacheDisplay(in: v.bounds, to: rep)
  try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1])); exit(0)
} }
// Draws the panel to a picture without touching the logo.
if let i = CommandLine.arguments.firstIndex(of: "--snapshot") { MainActor.assumeIsolated {
  let m = AppModel.shared; m.schedule.enabled = true
  if CommandLine.arguments.contains("--morse") { m.mode = .morse; m.draft = "Coffee?" }
  let v = NSHostingView(rootView: Panel(model: m).background(Color(nsColor: .windowBackgroundColor)))
  let w = NSWindow(contentRect: NSRect(origin: .zero, size: v.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
  w.contentView = v; v.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date() + 0.5)
  let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: rep)
  try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1])); exit(0)
} }
// Sends a message as the Send button does, and draws the panel while it's on its way.
if let i = CommandLine.arguments.firstIndex(of: "--send") {
  DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { MainActor.assumeIsolated {
    let m = AppModel.shared; m.mode = .breathe; m.mode = .morse; m.draft = CommandLine.arguments[i + 1]; m.send() } }
  DispatchQueue.main.asyncAfter(deadline: .now() + 6) { MainActor.assumeIsolated {
    let v = NSHostingView(rootView: Panel(model: .shared).background(Color(nsColor: .windowBackgroundColor)))
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: v.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
    w.contentView = v; v.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date() + 0.1)
    let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!; v.cacheDisplay(in: v.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 2])) } }
}
#endif
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
