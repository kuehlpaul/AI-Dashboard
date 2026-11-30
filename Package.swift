// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Odo",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "OdoCore"),
        .executableTarget(name: "Odo", dependencies: ["OdoCore"]),
        .testTarget(name: "OdoCoreTests", dependencies: ["OdoCore"]),
    ]
)
