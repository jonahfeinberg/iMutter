// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "iMutter",
    platforms: [.macOS("26.0")],
    dependencies: [
        // No traits: speech recognition only.
        .package(url: "https://github.com/FluidInference/FluidAudio", exact: "0.18.7", traits: []),
    ],
    targets: [.executableTarget(name: "iMutter", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")])],
    swiftLanguageModes: [.v5]
)
