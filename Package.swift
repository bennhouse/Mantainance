// swift-tools-version:6.0
// SPDX-License-Identifier: GPL-3.0-or-later
import PackageDescription

let package = Package(
    name: "Mantainance",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "Mantainance",
            path: "Sources/Mantainance",
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("SystemConfiguration"),
                             .linkedFramework("Carbon")]
        )
    ],
    swiftLanguageModes: [.v5]
)
