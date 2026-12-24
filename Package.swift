// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "PhysiologyEngine",
    platforms: [.macOS(.v15), .iOS(.v18), .watchOS(.v11), .tvOS(.v18), .visionOS(.v2)],
    products: [.library(name: "PhysiologyEngine", targets: ["PhysiologyEngine"])],
    targets: [
        // Disable the upstream app's DEBUG-only CatchUpProbe hook. This changes
        // no decision branch and keeps the engine source byte-identical.
        .target(name: "PhysiologyEngine", resources: [.copy("PrivacyInfo.xcprivacy")], swiftSettings: [.define("CATCHUP_BENCH")]),
        .executableTarget(name: "PhysiologyExample", dependencies: ["PhysiologyEngine"], path: "Examples/CommandLine", swiftSettings: [.swiftLanguageMode(.v6)]),
        .testTarget(name: "PhysiologyEngineTests", dependencies: ["PhysiologyEngine"], swiftSettings: [.define("CATCHUP_BENCH")])
    ],
    swiftLanguageModes: [.v5]
)
