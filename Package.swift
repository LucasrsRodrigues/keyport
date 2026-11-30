// swift-tools-version: 6.0
import PackageDescription

// Camadas (dependência só para baixo):
//   App/ (projeto Xcode, @main) → AppUI (SwiftUI) → Vault (SwiftData + Keychain) → OTPKit
//   AppUI → DesignSystem (tokens, componentes e marca do Figma)
// O núcleo (OTPKit) não depende de nada além de CryptoKit/Foundation.
let package = Package(
    name: "keyport",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "OTPKit", targets: ["OTPKit"]),
        .library(name: "Vault", targets: ["Vault"]),
        .library(name: "DesignSystem", targets: ["DesignSystem"]),
        .library(name: "AppUI", targets: ["AppUI"]),
    ],
    targets: [
        .target(name: "OTPKit"),
        .target(name: "Vault", dependencies: ["OTPKit"]),
        .target(name: "DesignSystem"),
        .target(name: "AppUI", dependencies: ["Vault", "OTPKit", "DesignSystem"]),
        // Ferramenta de desenvolvimento: gera o ícone do app e o banner do README (iguais ao Figma, página 03).
        .executableTarget(name: "Brand", dependencies: ["DesignSystem"]),
        // Ferramenta de desenvolvimento: renderiza telas em PNG (claro/escuro) para conferir com o Figma.
        .executableTarget(name: "Snapshots", dependencies: ["AppUI", "Vault", "OTPKit", "DesignSystem"]),
        .testTarget(name: "OTPKitTests", dependencies: ["OTPKit"]),
        .testTarget(name: "VaultTests", dependencies: ["Vault", "OTPKit"]),
        .testTarget(name: "AppUITests", dependencies: ["AppUI", "DesignSystem"]),
    ]
)
