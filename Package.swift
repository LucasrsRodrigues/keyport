// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "keyport",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "OTPKit", targets: ["OTPKit"]),
    ],
    targets: [
        // Núcleo sem dependências externas: só CryptoKit e Foundation.
        .target(name: "OTPKit"),
        .testTarget(name: "OTPKitTests", dependencies: ["OTPKit"]),
    ]
)
