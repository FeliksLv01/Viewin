// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ViewinCore",
    defaultLocalization: "en",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "ViewinSnapshot", targets: ["ViewinSnapshot"]),
        .library(name: "ViewinConnection", targets: ["ViewinConnection"]),
        .library(name: "ViewinWorkspace", targets: ["ViewinWorkspace"]),
        .executable(name: "viewin-lookin-bridge", targets: ["LookinBridge"]),
        .executable(name: "viewin", targets: ["ViewinCapture"]),
    ],
    dependencies: [
        .package(path: "../../ViewinSDK"),
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", exact: "0.9.20"),
    ],
    targets: [
        .executableTarget(name: "ViewinCapture", dependencies: ["ViewinConnection", "ViewinSnapshot"]),
        .target(name: "ViewinBridge", dependencies: [.product(name: "ViewinProtocol", package: "ViewinSDK")]),
        .executableTarget(name: "LookinBridge", dependencies: ["ViewinBridge", .product(name: "ViewinProtocol", package: "ViewinSDK"), .product(name: "ViewinTransport", package: "ViewinSDK")]),
        .target(name: "ViewinConnection", dependencies: ["ViewinBridge", .product(name: "ViewinTransport", package: "ViewinSDK"), "ViewinSnapshot", .product(name: "ViewinProtocol", package: "ViewinSDK")]),
        .target(name: "ViewinWorkspace", dependencies: ["ViewinConnection", "ViewinSnapshot", .product(name: "ViewinProtocol", package: "ViewinSDK")], resources: [.copy("Resources/Skills")]),
        .testTarget(name: "ViewinWorkspaceTests", dependencies: ["ViewinWorkspace", "ViewinTestSupport"]),
        .target(name: "ViewinTestSupport", dependencies: ["ViewinSnapshot"], path: "Tests/ViewinTestSupport", resources: [.copy("Fixtures")]),
        .target(name: "ViewinSnapshot", dependencies: [.product(name: "ViewinProtocol", package: "ViewinSDK"), .product(name: "ZIPFoundation", package: "ZIPFoundation")], resources: [.process("Resources")]),
        .testTarget(name: "ViewinConnectionTests", dependencies: ["LookinBridge", "ViewinBridge", "ViewinConnection", .product(name: "ViewinTransport", package: "ViewinSDK"), .product(name: "ViewinProtocol", package: "ViewinSDK")]),
        .testTarget(name: "ViewinSnapshotTests", dependencies: ["ViewinSnapshot", "ViewinTestSupport", .product(name: "ViewinProtocol", package: "ViewinSDK"), .product(name: "ZIPFoundation", package: "ZIPFoundation")]),
    ]
)
