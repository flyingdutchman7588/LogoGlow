import Foundation
import LogoCore

/// A second copy of this app that only waits. If the app dies without saying goodbye,
/// it gives the logo's brightness back to macOS, then exits.
enum Guard {
  private static var pipe: Pipe?
  static func launch() {
    guard let me = Bundle.main.executableURL else { return }
    let p = Process(), link = Pipe()
    p.executableURL = me; p.arguments = ["--guard"]; p.standardInput = link
    if (try? p.run()) != nil { pipe = link }
  }
  static func dismiss() {
    try? pipe?.fileHandleForWriting.write(contentsOf: Data([1])); try? pipe?.fileHandleForWriting.close(); pipe = nil
  }
  static func run() -> Never {
    signal(SIGINT, SIG_IGN); signal(SIGHUP, SIG_IGN)
    let said = FileHandle.standardInput.readDataToEndOfFile()
    if said.isEmpty {
      if let logo = SystemLogo() {
        if Lid.isClosed { Fader(logo).leaveForSleep(); logo.followLid() } else { Fader(logo).handBack() }
      }
      Lid.restoreSleep()  // or the Mac would stay awake in a bag
    }
    exit(0)
  }
}
