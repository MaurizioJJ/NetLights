// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "NetLights",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "NetLightsCore"),
        .executableTarget(name: "NetLights", dependencies: ["NetLightsCore"]),
        .executableTarget(name: "NetLightsChecks", dependencies: ["NetLightsCore"]),
    ]
)
