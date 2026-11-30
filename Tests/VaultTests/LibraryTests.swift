import Foundation
import OTPKit
import SwiftData
import Testing
@testable import Vault

@MainActor
private func makeLibrary() throws -> (Library, InMemoryVault) {
    let container = try LibraryStore.makeContainer(inMemory: true)
    let vault = InMemoryVault()
    return (Library(context: ModelContext(container), vault: vault), vault)
}

private let github = OTPAccount(issuer: "GitHub", name: "lucas@empresa.com", secret: Base32.decode("JBSWY3DPEHPK3PXP")!)

@Test @MainActor func defaultGroupsOnlyOnce() throws {
    let (library, _) = try makeLibrary()
    library.ensureDefaultGroups()
    library.ensureDefaultGroups()
    #expect(library.groups().map(\.name) == ["Empresa", "Pessoal"])
}

@Test @MainActor func addKeepsSecretOutOfTheDatabase() throws {
    let (library, vault) = try makeLibrary()
    library.ensureDefaultGroups()
    let empresa = library.groups()[0]
    let record = try library.add(github, to: empresa)
    #expect(vault.count == 1)
    #expect(record.title == "GitHub" && record.subtitle == "lucas@empresa.com")
    #expect(record.group?.id == empresa.id)
    #expect(!record.secretRef.isEmpty)
    // O registro não tem a semente; o código vem do cofre e bate com o OTPKit.
    let date = Date(timeIntervalSince1970: 1_700_000_000)
    #expect(try library.otp(for: record).code(at: date) == github.code(at: date))
}

@Test @MainActor func readsSecretFromVaultWhenNotCached() throws {
    let container = try LibraryStore.makeContainer(inMemory: true)
    let vault = InMemoryVault()
    let first = Library(context: ModelContext(container), vault: vault)
    first.ensureDefaultGroups()
    let record = try first.add(github, to: first.groups()[0])
    // Outra instância (app reaberto): sem cache, lê do cofre.
    let second = Library(context: first.context, vault: vault)
    #expect(try second.otp(for: record).secret == github.secret)
}

@Test @MainActor func copyUsesNextCodeInLastSeconds() throws {
    let (library, _) = try makeLibrary()
    library.ensureDefaultGroups()
    let record = try library.add(github, to: library.groups()[0])
    let early = Date(timeIntervalSince1970: 1_699_999_990) // 20 s restantes (período começa em …980)
    let late = Date(timeIntervalSince1970: 1_700_000_007)  // 3 s restantes
    #expect(try library.codeToCopy(for: record, at: early) == (github.code(at: early), false))
    let copied = try library.codeToCopy(for: record, at: late)
    #expect(copied.isNext && copied.code == github.nextCode(at: late))
    #expect(record.lastUsedAt == late)
}

@Test @MainActor func hotpAdvancesCounterOnCopy() throws {
    let (library, _) = try makeLibrary()
    library.ensureDefaultGroups()
    let secret = Data("12345678901234567890".utf8)
    let record = try library.add(OTPAccount(name: "srv", secret: secret, kind: .hotp(counter: 0)), to: library.groups()[0])
    #expect(try library.codeToCopy(for: record).code == "755224")
    #expect(try library.codeToCopy(for: record).code == "287082")
    #expect(record.counter == 2)
}

@Test @MainActor func deleteGroupMovesAccounts() throws {
    let (library, _) = try makeLibrary()
    library.ensureDefaultGroups()
    let (empresa, pessoal) = (library.groups()[0], library.groups()[1])
    let record = try library.add(github, to: empresa)
    #expect(throws: LibraryError.groupNotEmpty(count: 1)) { try library.deleteGroup(empresa, moveTo: nil) }
    #expect(throws: LibraryError.sameGroup) { try library.deleteGroup(empresa, moveTo: empresa) }
    try library.deleteGroup(empresa, moveTo: pessoal)
    #expect(library.groups().map(\.name) == ["Pessoal"])
    #expect(record.group?.id == pessoal.id)
    #expect(throws: LibraryError.lastGroup) { try library.deleteGroup(pessoal, moveTo: nil) }
}

@Test @MainActor func deleteAccountRemovesSecrets() throws {
    let (library, vault) = try makeLibrary()
    library.ensureDefaultGroups()
    let record = try library.add(github, to: library.groups()[0])
    try library.delete(record)
    #expect(vault.count == 0)
    #expect(library.accounts().isEmpty)
}

@Test @MainActor func newGroupGoesLast() throws {
    let (library, _) = try makeLibrary()
    library.ensureDefaultGroups()
    let clientes = library.addGroup(name: "  Clientes ", colorName: "orange", iconName: "briefcase")
    #expect(clientes.name == "Clientes")
    #expect(library.groups().last?.id == clientes.id)
}

/// O Keychain de verdade, num serviço só de teste (apagado no fim).
@Test func keychainRoundTrip() throws {
    let vault = KeychainVault(service: "app.keyport.tests.\(UUID().uuidString)")
    let ref = try vault.store(Data([1, 2, 3]), label: "teste", requireUserPresence: false)
    defer { try? vault.delete(ref: ref) }
    #expect(try vault.read(ref: ref, reason: "teste") == Data([1, 2, 3]))
    try vault.update(Data([4]), ref: ref)
    #expect(try vault.read(ref: ref, reason: "teste") == Data([4]))
    try vault.delete(ref: ref)
    #expect(throws: VaultError.notFound) { try vault.read(ref: ref, reason: "teste") }
}

@Test @MainActor func allAccountsFollowGroupOrder() throws {
    let (library, _) = try makeLibrary()
    library.ensureDefaultGroups()
    let (empresa, pessoal) = (library.groups()[0], library.groups()[1])
    let a = try library.add(OTPAccount(issuer: "A", name: "", secret: Data([1, 2, 3, 4, 5])), to: pessoal)
    let b = try library.add(OTPAccount(issuer: "B", name: "", secret: Data([1, 2, 3, 4, 6])), to: empresa)
    let c = try library.add(OTPAccount(issuer: "C", name: "", secret: Data([1, 2, 3, 4, 7])), to: empresa)
    #expect(library.accounts().map(\.id) == [b.id, c.id, a.id])
}

@Test @MainActor func findsDuplicateBySecret() throws {
    let (library, _) = try makeLibrary()
    library.ensureDefaultGroups()
    let record = try library.add(github, to: library.groups()[0])
    #expect(library.findDuplicate(secret: github.secret)?.id == record.id)
    #expect(library.findDuplicate(secret: Data([9, 9, 9])) == nil)
}

@Test func parseRecoveryCodes() {
    let pasted = """
    Seus códigos de recuperação:
    1. a7f3-9k2d   2. m4p8-x1qz
    3) t9w2-c6vn, h3j7-r8bs; a7f3-9k2d
    12345678
    """
    #expect(RecoveryCode.parse(pasted).map(\.code) == ["a7f3-9k2d", "m4p8-x1qz", "t9w2-c6vn", "h3j7-r8bs", "12345678"])
    #expect(RecoveryCode.parse("").isEmpty)
}

@Test @MainActor func passwordNeedsPresenceAndCanBeRemoved() async throws {
    let (library, vault) = try makeLibrary()
    library.ensureDefaultGroups()
    let record = try library.add(github, to: library.groups()[0])
    try library.setPassword("s3nh@", for: record)
    #expect(record.hasPassword)
    #expect(try await library.password(for: record) == "s3nh@")
    try library.setPassword("nova", for: record)
    #expect(try await library.password(for: record) == "nova")
    vault.allowPresence = false // Touch ID recusado
    await #expect(throws: VaultError.authenticationFailed) { try await library.password(for: record) }
    try library.setPassword(nil, for: record)
    #expect(!record.hasPassword && vault.count == 1)
}

@Test @MainActor func recoveryCodesKeepCountsOutsideTheVault() async throws {
    let (library, vault) = try makeLibrary()
    library.ensureDefaultGroups()
    let record = try library.add(github, to: library.groups()[0])
    var codes = RecoveryCode.parse("aaaa-1111 bbbb-2222 cccc-3333")
    codes[0].usedAt = Date()
    try library.setRecoveryCodes(codes, for: record)
    #expect(record.recoveryTotal == 3 && record.recoveryRemaining == 2)
    #expect(try await library.recoveryCodes(for: record) == codes)
    try library.delete(record)
    #expect(vault.count == 0) // semente e códigos apagados juntos
}

@Test @MainActor func archiveFavoritesAndSearch() throws {
    let (library, _) = try makeLibrary()
    library.ensureDefaultGroups()
    let record = try library.add(github, to: library.groups()[0])
    record.email = "qa@acme.test"
    record.url = "https://staging.acme.test/login"
    library.setFavorite(record, true)
    #expect(record.isFavorite)
    library.setArchived(record, true)
    #expect(library.accounts().isEmpty && library.allAccounts().count == 1)
    #expect(AccountSearch.matches(record, query: "acme staging"))
    #expect(AccountSearch.matches(record, query: "GIT"))
    #expect(AccountSearch.matches(record, query: "empresa")) // nome do grupo
    #expect(!AccountSearch.matches(record, query: "gitlab"))
}
