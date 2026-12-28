// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Ember",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Ember",
            // The signature is only published, next to the rules: the bundled copy is covered by the app's.
            exclude: ["Resources/price-rules.json.sig"],
            resources: [.copy("Resources/pricing.json"), .copy("Resources/pricing-fallbacks.json"),
                        .copy("Resources/price-rules.json"), .copy("Resources/Fonts")],
            swiftSettings: []
        ),
        .testTarget(name: "EmberTests", dependencies: ["Ember"])
    ]
)
