// swift-tools-version:5.9
import PackageDescription
let package = Package(
  name: "LogoGlow", platforms: [.macOS("14.2")],
  targets: [
    .target(name: "LogoCore"),
    .executableTarget(name: "LogoGlow", dependencies: ["LogoCore"]),
    .executableTarget(name: "CoreTests", dependencies: ["LogoCore"]),
    .executableTarget(name: "LiveCheck", dependencies: ["LogoCore"]),
  ])
