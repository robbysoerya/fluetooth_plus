// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "fluetooth_plus",
    platforms: [
        .iOS("13.0")
    ],
    products: [
        .library(name: "fluetooth-plus", targets: ["fluetooth_plus"])
    ],
    dependencies: [],
    targets: [
        .target(
            name: "fluetooth_plus",
            dependencies: [],
            resources: [
                .process("PrivacyInfo.xcprivacy")
            ]
        )
    ]
)
