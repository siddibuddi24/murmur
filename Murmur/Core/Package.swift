// swift-tools-version: 6.2
// Logic with no screen, microphone or network, so it can be tested quickly.
import PackageDescription
let package = Package(name: "MurmurCore", platforms: [.iOS(.v26), .macOS(.v26)],
    products: [.library(name: "MurmurCore", targets: ["MurmurCore"])],
    targets: [.target(name: "MurmurCore", swiftSettings: [.swiftLanguageMode(.v5)]),
              .testTarget(name: "MurmurCoreTests", dependencies: ["MurmurCore"], swiftSettings: [.swiftLanguageMode(.v5)])])
