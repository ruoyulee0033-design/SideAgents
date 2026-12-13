// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SideAgents",
    platforms: [.macOS(.v15)],
    products: [.executable(name: "SideAgents", targets: ["SideAgents"])],
    targets: [
        .executableTarget(name: "SideAgents", resources: [.copy("Translations.json")]),
        .testTarget(name: "SideAgentsTests", dependencies: ["SideAgents"])
    ],
    swiftLanguageModes: [.v5]
)
