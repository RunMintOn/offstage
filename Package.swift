// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "offstage",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "offstage", targets: ["OffstageCLI"]),
        .executable(name: "offstage-host", targets: ["OffstageHost"]),
        .executable(name: "offstage-fixture", targets: ["OffstageFixture"]),
    ],
    targets: [
        .target(name: "OffstageProtocol"),
        .target(
            name: "DisplayBridge",
            cSettings: [.unsafeFlags(["-fobjc-arc"])],
            linkerSettings: [.linkedFramework("ApplicationServices")]
        ),
        .executableTarget(name: "OffstageCLI", dependencies: ["OffstageProtocol"]),
        .executableTarget(name: "OffstageHost", dependencies: ["OffstageProtocol", "DisplayBridge"],
                          resources: [.copy("Workbench")]),
        .executableTarget(name: "OffstageFixture"),
        .testTarget(name: "OffstageHostTests", dependencies: ["OffstageHost", "OffstageProtocol"]),
    ]
)
