import Foundation
import OTPKit
import SwiftData
import Testing
@testable import Vault

@MainActor
private func library() throws -> (Library, InMemoryVault) {
    let vault = InMemoryVault()
    let lib = Library(context: ModelContext(try LibraryStore.makeContainer(inMemory: true)), vault: vault)
    lib.ensureDefaultGroups()
    return (lib, vault)
}

@Test func sealAndOpen() throws {
    let payload = BackupPayload(groups: [], accounts: [])
    let data = try BackupCrypto.seal(payload, password: "correct horse", iterations: 1000)
    let text = String(decoding: data, as: UTF8.self)
    #expect(text.contains("keyport-backup") && text.contains("PBKDF2-HMAC-SHA256"))
    #expect(try BackupCrypto.open(data, password: "correct horse") == payload)
    #expect(throws: BackupError.wrongPassword) { try BackupCrypto.open(data, password: "wrong horse") }
    #expect(throws: BackupError.notABackup) { try BackupCrypto.open(Data("{}".utf8), password: "x") }
    #expect(throws: BackupError.weakPassword) { try BackupCrypto.seal(payload, password: "curta") }
}

@Test func keyDerivationMatchesKnownVector() {
    // PBKDF2-HMAC-SHA256("password", "salt", 1 iteração, 32 bytes) — RFC 7914 §11 / vetores públicos.
    let key = BackupCrypto.deriveKey(password: "password", salt: Data("salt".utf8), iterations: 1)
    let hex = key.withUnsafeBytes { Data($0) }.map { String(format: "%02x", $0) }.joined()
    #expect(hex == "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b")
}

@Test @MainActor func fullRoundTripWithCredentials() throws {
    let (source, _) = try library()
    let empresa = source.groups()[0]
    let clientes = source.addGroup(name: "Clientes", colorName: "orange", iconName: "briefcase")
    clientes.protection = GroupProtection.everyCopy.rawValue
    let gh = try source.add(OTPAccount(issuer: "GitHub", name: "lucas", secret: Data(repeating: 1, count: 10)), to: empresa)
    let acme = try source.add(OTPAccount(issuer: "Acme", name: "qa", secret: Data(repeating: 2, count: 10), kind: .hotp(counter: 7)), to: clientes)
    acme.email = "qa@acme.test"
    try source.setPassword("s3nh@-teste", for: acme)
    try source.setRecoveryCodes(RecoveryCode.parse("aaaa-1111 bbbb-2222"), for: acme)
    source.setFavorite(gh, true)

    let data = try BackupCrypto.seal(try source.makeBackup(), password: "senha-do-backup", iterations: 1000)
    let (target, _) = try library()
    let summary = try target.restore(try BackupCrypto.open(data, password: "senha-do-backup"))
    #expect(summary == Library.RestoreSummary(added: 2, skippedDuplicates: 0, groupsCreated: 1, invalid: 0))

    let restored = target.allAccounts()
    let acme2 = try #require(restored.first { $0.issuer == "Acme" })
    #expect(acme2.group?.name == "Clientes" && acme2.group?.protection == GroupProtection.everyCopy.rawValue)
    #expect(acme2.email == "qa@acme.test" && acme2.counter == 7)
    #expect(try target.vault.readSkippingPresence(ref: acme2.passwordRef!) == Data("s3nh@-teste".utf8))
    #expect(acme2.recoveryTotal == 2)
    #expect(restored.first { $0.issuer == "GitHub" }?.isFavorite == true)
    #expect(try target.otp(for: acme2).secret == Data(repeating: 2, count: 10))

    // Restaurar de novo: tudo duplicado, nada muda.
    let again = try target.restore(try BackupCrypto.open(data, password: "senha-do-backup"))
    #expect(again.added == 0 && again.skippedDuplicates == 2 && target.allAccounts().count == 2)
}

@Test @MainActor func exportSingleGroup() throws {
    let (lib, _) = try library()
    let (empresa, pessoal) = (lib.groups()[0], lib.groups()[1])
    _ = try lib.add(OTPAccount(issuer: "A", name: "", secret: Data(repeating: 3, count: 10)), to: empresa)
    _ = try lib.add(OTPAccount(issuer: "B", name: "", secret: Data(repeating: 4, count: 10)), to: pessoal)
    let payload = try lib.makeBackup(group: pessoal)
    #expect(payload.groups.map(\.name) == ["Pessoal"])
    #expect(payload.accounts.map(\.issuer) == ["B"])
}
