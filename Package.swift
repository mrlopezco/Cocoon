// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "Cocoon",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Cocoon",
            path: "Sources/Cocoon",
            linkerSettings: [
                .linkedFramework("IOBluetooth"),
                .linkedFramework("Cocoa"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UserNotifications"),
            ]
        ),
    ]
)
