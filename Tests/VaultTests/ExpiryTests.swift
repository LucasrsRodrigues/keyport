import Foundation
import OTPKit
import SwiftData
import Testing
@testable import Vault

private let day: TimeInterval = 86_400

@Test func expiryStates() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    #expect(Expiry(expiresAt: nil, now: now) == .none)
    #expect(Expiry(expiresAt: now.addingTimeInterval(-60), now: now) == .expired)
    #expect(Expiry(expiresAt: now.addingTimeInterval(30 * day), now: now) == .valid(days: 30))
    #expect(Expiry(expiresAt: now.addingTimeInterval(7 * day), now: now) == .soon(days: 7))
    #expect(Expiry(expiresAt: now.addingTimeInterval(3 * day), now: now).badge == "vence em 3 d")
    #expect(Expiry.expired.badge == "vencida")
    #expect(Expiry.valid(days: 30).badge == nil)
}

@Test @MainActor func groupDefaultValidityAndArchiveExpired() throws {
    let container = try LibraryStore.makeContainer(inMemory: true)
    let library = Library(context: ModelContext(container), vault: InMemoryVault())
    library.ensureDefaultGroups()
    let clientes = library.addGroup(name: "Clientes", colorName: "orange", iconName: "folder")
    clientes.defaultValidityDays = 90
    let a = try library.add(OTPAccount(issuer: "Acme", name: "qa", secret: Data(repeating: 1, count: 10)), to: clientes)
    let b = try library.add(OTPAccount(issuer: "Beta", name: "qa", secret: Data(repeating: 2, count: 10)), to: library.groups()[0])
    #expect(a.expiry().badge == nil && a.expiresAt != nil)
    #expect(b.expiresAt == nil)

    let later = Date.now.addingTimeInterval(91 * day)
    #expect(library.expiredAccounts(at: later).map(\.id) == [a.id])
    #expect(library.archiveExpired(at: later) == 1)
    #expect(a.archived && !b.archived)
    #expect(library.expiredAccounts(at: later).isEmpty)
}

@Test @MainActor func backupKeepsClientAndExpiry() throws {
    let container = try LibraryStore.makeContainer(inMemory: true)
    let library = Library(context: ModelContext(container), vault: InMemoryVault())
    library.ensureDefaultGroups()
    let group = library.groups()[0]
    group.defaultValidityDays = 30
    let record = try library.add(OTPAccount(issuer: "Acme", name: "qa", secret: Data(repeating: 3, count: 10)), to: group)
    record.client = "Projeto X"
    let date = Date(timeIntervalSince1970: 1_900_000_000)
    record.expiresAt = date
    let payload = try library.makeBackup()

    let other = Library(context: ModelContext(try LibraryStore.makeContainer(inMemory: true)), vault: InMemoryVault())
    _ = try other.restore(payload)
    let restored = try #require(other.allAccounts().first)
    #expect(restored.client == "Projeto X" && restored.expiresAt == date)

    // Backups antigos (sem os campos novos) ainda abrem.
    let json = try JSONEncoder().encode(payload)
    var object = try JSONSerialization.jsonObject(with: json) as! [String: Any]
    var accounts = object["accounts"] as! [[String: Any]]
    accounts[0].removeValue(forKey: "client"); accounts[0].removeValue(forKey: "expiresAt")
    object["accounts"] = accounts
    let old = try JSONDecoder().decode(BackupPayload.self, from: JSONSerialization.data(withJSONObject: object))
    #expect(old.accounts[0].client == nil && old.accounts[0].expiresAt == nil)
}
