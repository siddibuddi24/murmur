// swift-tools-version: 6.2
// Thin wrapper so FluidAudio is built with speech recognition only.
import PackageDescription
let package = Package(name: "Speech", platforms: [.iOS(.v26), .macOS(.v26)],
    products: [.library(name: "Speech", targets: ["Speech"])],
    dependencies: [.package(url: "https://github.com/FluidInference/FluidAudio", exact: "0.18.8", traits: [])],
    targets: [.target(name: "Speech", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")])])
