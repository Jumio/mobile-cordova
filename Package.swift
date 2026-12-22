// swift-tools-version:5.9

import PackageDescription

let package = Package(
    name: "cordova-plugin-jumio-mobilesdk",
    platforms: [.iOS(.v15)],
    products: [
        .library(name: "cordova-plugin-jumio-mobilesdk", targets: ["cordova-plugin-jumio-mobilesdk"])
    ],
    dependencies: [
        // This must be included as a dependency, with this format for it to work.
        .package(url: "https://github.com/apache/cordova-ios.git", branch: "master"),
        .package(url: "https://github.com/Jumio/mobile-sdk-ios.git", .upToNextMinor(from: "4.20.0"))
    ],
    targets: [
        .target(
            name: "cordova-plugin-jumio-mobilesdk",
            dependencies: [
                .product(name: "Cordova", package: "cordova-ios"),
                .product(name: "Jumio", package: "mobile-sdk-ios"),
                .product(name: "JumioDefaultUI", package: "mobile-sdk-ios"),
                .product(name: "JumioLiveness", package: "mobile-sdk-ios"),
                .product(name: "JumioNFC", package: "mobile-sdk-ios"),
                .product(name: "JumioLocalization", package: "mobile-sdk-ios")
            ],
            path: "src/ios"
        )
    ]
)
