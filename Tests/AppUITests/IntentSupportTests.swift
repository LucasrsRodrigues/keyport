import AppKit
import Foundation
import OTPKit
import SwiftData
import Testing
import Vault
@testable import AppUI

@MainActor
private func setup() throws -> (AppServices, FakeAuthenticator, AccountRecord, AccountRecord) {
    UserDefaults.standard.removeObject(forKey: AppSettings.spotlightEnabled)
    let auth = FakeAuthenticator()
    let s = AppServices(container: try LibraryStore.makeContainer(inMemory: true), vault: InMemoryVault(), authenticator: auth)
    s.library.ensureDefaultGroups()
    let (empresa, pessoal) = (s.library.groups()[0], s.library.groups()[1])
    let gh = try s.library.add(OTPAccount(issuer: "GitHub", name: "lucas", secret: Data(repeating: 1, count: 10)), to: empresa)
    let nu = try s.library.add(OTPAccount(issuer: "Nubank", name: "cpf", secret: Data(repeating: 2, count: 10)), to: pessoal)
    return (s, auth, gh, nu)
}

@Test @MainActor func spotlightListsOnlyVisibleAccounts() throws {
    let (s, _, gh, nu) = try setup()
    #expect(Set(IntentSupport.spotlightAccounts(s).map(\.id)) == [gh.id, nu.id])
    nu.group?.showInSpotlight = false
    s.library.setArchived(gh, true)
    #expect(IntentSupport.spotlightAccounts(s).isEmpty)
    s.library.setArchived(gh, false)
    #expect(IntentSupport.search("git", s).map(\.title) == ["GitHub"])
    #expect(IntentSupport.search("nubank", s).isEmpty) // grupo escondido do Spotlight
    UserDefaults.standard.set(false, forKey: AppSettings.spotlightEnabled)
    defer { UserDefaults.standard.removeObject(forKey: AppSettings.spotlightEnabled) }
    #expect(IntentSupport.spotlightAccounts(s).isEmpty)
}

@Test @MainActor func intentCopyRespectsProtectionAndLock() async throws {
    let (s, auth, gh, nu) = try setup()
    let message = try await IntentSupport.copy(.code, accountID: gh.id, s)
    #expect(message.hasSuffix("de GitHub (Empresa) copiado"))
    #expect(auth.calls == 0)
    gh.group?.protection = GroupProtection.everyCopy.rawValue
    auth.answer = false
    await #expect(throws: IntentFailure.cancelled) { try await IntentSupport.copy(.code, accountID: gh.id, s) }
    auth.answer = true
    _ = try await IntentSupport.copy(.code, accountID: gh.id, s)
    s.lock()
    _ = try await IntentSupport.copy(.code, accountID: nu.id, s) // desbloqueia primeiro
    #expect(!s.isLocked)
    await #expect(throws: IntentFailure.missing("e-mail")) { try await IntentSupport.copy(.email, accountID: nu.id, s) }
    await #expect(throws: IntentFailure.missing("senha")) { try await IntentSupport.copy(.password, accountID: nu.id, s) }
    nu.email = "eu@x.com"
    let email = try await IntentSupport.copy(.email, accountID: nu.id, s)
    #expect(email == "E-mail de Nubank (Pessoal) copiado")
    await #expect(throws: IntentFailure.notFound) { try await IntentSupport.copy(.code, accountID: UUID(), s) }
}
