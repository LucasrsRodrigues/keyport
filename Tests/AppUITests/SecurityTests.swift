import Foundation
import OTPKit
import SwiftData
import Testing
import Vault
@testable import AppUI

/// Touch ID de mentira: responde `answer` e conta os pedidos.
final class FakeAuthenticator: Authenticating, @unchecked Sendable {
    var answer = true
    private(set) var calls = 0
    func authenticate(reason: String) async -> Bool { calls += 1; return answer }
}

@MainActor
private func services(_ protection: GroupProtection) throws -> (AppServices, AccountRecord, FakeAuthenticator) {
    let auth = FakeAuthenticator()
    let s = AppServices(container: try LibraryStore.makeContainer(inMemory: true), vault: InMemoryVault(), authenticator: auth)
    s.library.ensureDefaultGroups()
    let group = s.library.groups()[0]
    group.protection = protection.rawValue
    let record = try s.library.add(OTPAccount(issuer: "GitHub", name: "x", secret: Data(repeating: 1, count: 10)), to: group)
    return (s, record, auth)
}

@Test @MainActor func unprotectedGroupNeverAsks() async throws {
    let (s, record, auth) = try services(.none)
    #expect(s.isCodeVisible(record))
    #expect(s.display(for: record, at: .now)?.code != nil)
    #expect(await s.authorize(record, reason: "t"))
    #expect(auth.calls == 0)
}

@Test @MainActor func oncePerSessionAsksOnceUntilLock() async throws {
    let (s, record, auth) = try services(.oncePerSession)
    #expect(!s.isCodeVisible(record))
    #expect(s.display(for: record, at: .now)?.locked == true)
    #expect(await s.authorize(record, reason: "t"))
    #expect(await s.authorize(record, reason: "t"))
    #expect(auth.calls == 1 && s.isCodeVisible(record))
    s.lock()
    #expect(!s.isCodeVisible(record))
    #expect(await s.authorize(record, reason: "t")) // desbloqueia + libera o grupo de novo
    #expect(auth.calls == 3 && !s.isLocked)
}

@Test @MainActor func everyCopyRevealsFor30Seconds() async throws {
    let (s, record, auth) = try services(.everyCopy)
    #expect(await s.authorize(record, reason: "t"))
    #expect(await s.authorize(record, reason: "t"))
    #expect(auth.calls == 2) // sempre pede
    #expect(s.isCodeVisible(record))
    #expect(!s.isCodeVisible(record, at: Date().addingTimeInterval(31)))
}

@Test @MainActor func refusedTouchIDKeepsItLocked() async throws {
    let (s, record, auth) = try services(.everyCopy)
    auth.answer = false
    #expect(!(await s.authorize(record, reason: "t")))
    #expect(!s.isCodeVisible(record))
    s.lock()
    #expect(!(await s.unlock()) && s.isLocked)
    auth.answer = true
    #expect(await s.unlock() && !s.isLocked)
}
