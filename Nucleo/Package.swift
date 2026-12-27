// swift-tools-version:5.9
import PackageDescription

// La lógica que no depende del iPhone va aparte, para poder probarla sola.
let package = Package(
  name: "Nucleo",
  platforms: [.macOS(.v13)],
  targets: [
    .target(name: "Nucleo"),
    .testTarget(name: "NucleoTests", dependencies: ["Nucleo"]),
  ]
)
