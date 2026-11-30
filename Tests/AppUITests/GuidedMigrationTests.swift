import Foundation
import Importers
import OTPKit
import Testing
@testable import AppUI

private let otp = OTPAccount(issuer: "Binance", name: "lucas", secret: Data(repeating: 4, count: 10))

@Test @MainActor func guidedProgressIsSavedAndNeedsAValidCode() throws {
    let defaults = try #require(UserDefaults(suiteName: "keyport.tests.guided.\(UUID().uuidString)"))
    let store = GuidedMigration(defaults: defaults)
    store.add("Binance", url: "https://binance.com", source: .authy)
    store.add("binance", source: .authy)            // repetida: ignora
    store.add("Outlook", source: .microsoft)
    #expect(store.progress(for: .authy) == (0, 1) && store.progress(for: .microsoft) == (0, 1))

    let entry = try #require(store.entries(for: .authy).first)
    let account = UUID()
    store.attach(account, to: entry.id)
    let date = Date(timeIntervalSince1970: 1_800_000_000)
    #expect(!store.complete(entry.id, code: "000000", otp: otp, at: date) || otp.code(at: date) == "000000")
    #expect(store.complete(entry.id, code: otp.code(at: date.addingTimeInterval(-30)), otp: otp, at: date))

    // Outra instância lê o que ficou salvo.
    let reopened = GuidedMigration(defaults: defaults)
    #expect(reopened.progress(for: .authy) == (1, 1))
    #expect(reopened.entries(for: .authy).first?.accountID == account)
    reopened.clearDone(.authy)
    #expect(reopened.entries(for: .authy).isEmpty && reopened.entries(for: .microsoft).count == 1)
}

@Test func collectorKeepsCredentialsFromFiles() {
    var collector = ImportCollector()
    let result = ImportResult(format: .bitwarden, accounts: [
        ImportedAccount(otp: otp, email: "qa@cliente.com", password: "pw", url: "https://binance.com", notes: "n"),
        ImportedAccount(otp: OTPAccount(issuer: "Dup", name: "x", secret: Data(repeating: 9, count: 10))),
    ], skipped: ["Velho: tipo motp não suportado"])
    let added = collector.ingest(result, defaultGroup: nil) { $0 == Data(repeating: 9, count: 10) ? "Dup (Pessoal)" : nil }
    #expect(added == 2)
    #expect(collector.items[0].email == "qa@cliente.com" && collector.items[0].password == "pw" && collector.items[0].hasCredentials)
    #expect(collector.items[1].include == false && collector.items[1].duplicateOf == "Dup (Pessoal)")
    #expect(collector.skipped == ["Velho: tipo motp não suportado"])
    #expect(collector.ingest(result, defaultGroup: nil) { _ in nil } == 0)
}
