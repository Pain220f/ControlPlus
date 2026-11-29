// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "ControlPlus",
    platforms: [.macOS("14.2")],
    targets: [
        .executableTarget(
            name: "ControlPlus",
            path: "Sources/ControlPlus",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("IOKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ServiceManagement"),
                // Embed Info.plist into the binary too, so TCC sees the usage strings
                // even when the executable is launched outside the .app bundle.
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Resources/Info.plist",
                ]),
            ]
        ),
    ]
)
