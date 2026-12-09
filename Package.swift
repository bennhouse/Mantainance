// swift-tools-version:6.0
// SPDX-License-Identifier: GPL-3.0-or-later
import PackageDescription

let package = Package(
    name: "Maintenance",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "Maintenance",
            path: "Sources/Maintenance",
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("SystemConfiguration"),
                             .linkedFramework("Carbon")]
        )
    ],
    swiftLanguageModes: [.v5]
)
