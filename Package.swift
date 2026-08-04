// swift-tools-version: 6.1

import PackageDescription

let package = Package(
    name: "ResearchWorkbench",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ResearchWorkbench", targets: ["ResearchWorkbench"])
    ],
    targets: [
        .executableTarget(
            name: "ResearchWorkbench",
            path: "Sources/ResearchWorkbench",
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "ResearchWorkbenchTests",
            dependencies: ["ResearchWorkbench"],
            path: "Tests/ResearchWorkbenchTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
