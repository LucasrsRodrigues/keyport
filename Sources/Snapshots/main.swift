import AppKit
import AppUI
import DesignSystem
import Foundation
import OTPKit
import SwiftData
import SwiftUI
import Vault

// swift run Snapshots <pasta>: renderiza a lista de contas (claro/escuro, normal/últimos 5 s)
// com as contas de exemplo do Figma 01, para comparar sem abrir o app.

@MainActor
func png(_ view: some View, scheme: ColorScheme) -> Data? {
    let r = ImageRenderer(content: view.environment(\.colorScheme, scheme))
    r.scale = 2
    guard let cg = r.cgImage else { return nil }
    return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
}

let out = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "snapshots")

MainActor.assumeIsolated {
    try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    let container = try! LibraryStore.makeContainer(inMemory: true)
    let services = AppServices(container: container, vault: InMemoryVault())
    let library = services.library
    library.ensureDefaultGroups()
    let empresa = library.groups()[0], pessoal = library.groups()[1]
    let samples: [(String, String, GroupRecord, OTPKind)] = [
        ("GitHub", "lucas@empresa.com", empresa, .totp(period: 30)),
        ("Google Workspace", "lucas@empresa.com", empresa, .totp(period: 30)),
        ("AWS Console", "root · conta 4821-0093", empresa, .totp(period: 30)),
        ("Slack", "empresa.slack.com", empresa, .totp(period: 30)),
        ("Nubank", "CPF •••.123", pessoal, .totp(period: 30)),
        ("Servidor legado", "admin", pessoal, .hotp(counter: 12)),
    ]
    for (i, (issuer, name, group, kind)) in samples.enumerated() {
        let secret = Data((0..<20).map { UInt8(truncatingIfNeeded: $0 &* 13 &+ i) })
        _ = try! library.add(OTPAccount(issuer: issuer, name: name, secret: secret, kind: kind), to: group)
    }
    let normal = Date(timeIntervalSince1970: 1_699_999_992)   // 18 s restantes
    let expiring = Date(timeIntervalSince1970: 1_700_000_007) // 3 s restantes
    for (scheme, tag) in [(ColorScheme.light, "claro"), (.dark, "escuro")] {
        for (date, state) in [(normal, "normal"), (expiring, "ultimos5s")] {
            let file = out.appendingPathComponent("lista-\(tag)-\(state).png")
            try? png(SnapshotViews.accountList(services: services, date: date), scheme: scheme)?.write(to: file)
            print("✓ \(file.lastPathComponent)")
        }
        let launcher = out.appendingPathComponent("launcher-\(tag).png")
        try? png(SnapshotViews.launcherRows(services: services, date: normal), scheme: scheme)?.write(to: launcher)
        print("✓ \(launcher.lastPathComponent)")
    }
}
