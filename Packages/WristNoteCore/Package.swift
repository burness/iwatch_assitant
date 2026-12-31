// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WristNoteCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
        .watchOS(.v10)
    ],
    products: [
        .library(name: "WristNoteCore", targets: ["WristNoteCore"])
    ],
    targets: [
        .target(name: "WristNoteCore"),
        .testTarget(name: "WristNoteCoreTests", dependencies: ["WristNoteCore"])
    ],
    swiftLanguageModes: [.v5]
)

