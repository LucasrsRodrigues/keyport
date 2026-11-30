// swift-tools-version: 6.0
import PackageDescription

// Fase 0 do Keyport: provas descartáveis antes da interface.
let package = Package(
    name: "Phase0",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "otp", targets: ["otp"]),
    ],
    dependencies: [
        .package(path: ".."),
    ],
    targets: [
        .executableTarget(name: "otp", dependencies: [.product(name: "OTPKit", package: "keyport")]),
    ]
)
