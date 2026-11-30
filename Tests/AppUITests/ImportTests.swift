import DesignSystem
import Foundation
import OTPKit
import Testing
@testable import AppUI

private func account(_ issuer: String, _ seed: UInt8) -> OTPAccount {
    OTPAccount(issuer: issuer, name: "\(issuer.lowercased())@x.com", secret: Data((0..<20).map { $0 &+ seed }))
}

@Test func collectsAllBatchesOfAGoogleExport() {
    var collector = ImportCollector()
    let group = UUID()
    let lote1 = GoogleMigration.encode([account("GitHub", 1), account("Slack", 2)], batchSize: 2, batchIndex: 0, batchID: 77)
    let lote2 = GoogleMigration.encode([account("AWS", 3)], batchSize: 2, batchIndex: 1, batchID: 77)

    #expect(collector.ingest(lote1, defaultGroup: group, existing: { _ in nil }) == .migration(added: 2, batch: 1, of: 2))
    #expect(collector.missingBatches == "Falta o lote 2 de 2 — leia o próximo QR no celular.")
    #expect(collector.ingest(lote1, defaultGroup: group, existing: { _ in nil }) == .alreadyRead)
    #expect(collector.ingest(lote2, defaultGroup: group, existing: { _ in nil }) == .migration(added: 1, batch: 2, of: 2))
    #expect(collector.missingBatches == nil)
    #expect(collector.batchSummary == "2 de 2 QR de exportação lidos")
    #expect(collector.items.map(\.account.issuer) == ["GitHub", "Slack", "AWS"])
    #expect(collector.items.allSatisfy { $0.include && $0.groupID == group })
    #expect(collector.selectedCount == 3)
}

@Test func duplicatesFromVaultComeUnchecked() {
    var collector = ImportCollector()
    let known = account("GitHub", 1)
    let uri = GoogleMigration.encode([known, account("Discord", 9)])
    _ = collector.ingest(uri, defaultGroup: nil, existing: { $0 == known.secret ? "GitHub (Empresa)" : nil })
    #expect(collector.items[0].duplicateOf == "GitHub (Empresa)" && !collector.items[0].include)
    #expect(collector.items[1].duplicateOf == nil && collector.items[1].include)
    #expect(collector.selectedCount == 1)
}

@Test func singleLinksOtherQRsAndSkipped() {
    var collector = ImportCollector()
    let link = account("Nubank", 4).uri
    #expect(collector.ingest(link, defaultGroup: nil, existing: { _ in nil }) == .single(added: true))
    #expect(collector.ingest(link, defaultGroup: nil, existing: { _ in nil }) == .single(added: false))
    #expect(collector.ingest("https://example.com", defaultGroup: nil, existing: { _ in nil }) == .notMFA)
    #expect(collector.ingest("otpauth-migration://offline?data=%%%", defaultGroup: nil, existing: { _ in nil }) == .invalid("QR de exportação do Google ilegível"))
    #expect(collector.items.count == 1)
}

@Test func changingDefaultGroupMovesOnlyUntouchedRows() {
    var collector = ImportCollector()
    let (a, b, c) = (UUID(), UUID(), UUID())
    _ = collector.ingest(GoogleMigration.encode([account("A", 1), account("B", 2)]), defaultGroup: a, existing: { _ in nil })
    collector.setGroup(collector.items[1].id, c)
    collector.changeDefaultGroup(from: a, to: b)
    #expect(collector.items.map(\.groupID) == [b, c])
    collector.setInclude(collector.items[0].id, false)
    #expect(collector.selectedCount == 1)
}

@Test func issuerBrandColors() {
    #expect(IssuerCatalog.color(for: "GitHub") != nil)
    #expect(IssuerCatalog.color(for: "AWS Console") == IssuerCatalog.color(for: "aws"))
    #expect(IssuerCatalog.color(for: "Itaú") == IssuerCatalog.color(for: "itau"))
    #expect(IssuerCatalog.color(for: "Google Workspace") == IssuerCatalog.color(for: "googleworkspace"))
    #expect(IssuerCatalog.color(for: "Empresa XPTO interna") == nil)
    #expect(IssuerCatalog.color(for: "") == nil)
}
