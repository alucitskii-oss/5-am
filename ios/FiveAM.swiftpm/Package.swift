// swift-tools-version: 5.9

// Формат «App Playground»: открывается в Xcode на Mac и в Swift Playgrounds на iPad.

import PackageDescription
import AppleProductTypes

let package = Package(
    name: "FiveAM",
    platforms: [
        .iOS("17.0")
    ],
    products: [
        .iOSApplication(
            name: "5am",
            targets: ["AppModule"],
            bundleIdentifier: "com.fiveam.client",
            teamIdentifier: "",
            displayVersion: "0.2",
            bundleVersion: "2",
            appIcon: .placeholder(icon: .coffee),
            accentColor: .presetColor(.brown),
            supportedDeviceFamilies: [
                .phone
            ],
            supportedInterfaceOrientations: [
                .portrait
            ]
        )
    ],
    targets: [
        .executableTarget(
            name: "AppModule",
            path: ".",
            resources: [
                .process("Resources")
            ]
        )
    ]
)
