// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FirestoneUIPrototype",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "FirestoneUIPrototype", targets: ["FirestoneUIPrototype"])],
    targets: [
        .executableTarget(
            name: "FirestoneUIPrototype",
            path: "Sources/FirestoneUIPrototype",
            resources: [.copy("Resources")]
        )
    ]
)
