// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "AgentSupervisorMac",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .executable(
            name: "AgentSupervisorMac",
            targets: ["AgentSupervisorMac"]
        ),
    ],
    targets: [
        .executableTarget(
            name: "AgentSupervisorMac",
            path: "Sources/AgentSupervisorMac"
        ),
    ]
)
