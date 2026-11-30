import Foundation
import OTPKit
import SwiftData
import Testing
@testable import Vault

@MainActor
private func library() throws -> Library {
    let lib = Library(context: ModelContext(try LibraryStore.makeContainer(inMemory: true)), vault: InMemoryVault())
    lib.ensureDefaultGroups()
    return lib
}

@Test @MainActor func healthFindsEachKindOfAlert() throws {
    let lib = try library()
    let group = lib.groups()[0]
    let shared = Data(repeating: 1, count: 10)
    let a = try lib.add(OTPAccount(issuer: "GitHub", name: "a", secret: shared), to: group)
    let b = try lib.add(OTPAccount(issuer: "GitHub", name: "b", secret: shared), to: lib.groups()[1])
    let aws = try lib.add(OTPAccount(issuer: "AWS", name: "root", secret: Data(repeating: 2, count: 10)), to: group)
    let acme = try lib.add(OTPAccount(issuer: "Acme", name: "qa", secret: Data(repeating: 3, count: 10)), to: group)
    for r in [a, b, acme] { r.recoveryTotal = 10 }
    aws.recoveryTotal = 10; aws.recoveryUsed = 8
    acme.expiresAt = Date.now.addingTimeInterval(-86_400)

    let now = Date.now
    var health = lib.health(backupEnabled: true, lastBackup: now.addingTimeInterval(-40 * 86_400), now: now)
    #expect(health.expired.map(\.id) == [acme.id])
    #expect(health.duplicates.count == 1 && Set(health.duplicates[0].map(\.id)) == [a.id, b.id])
    #expect(health.lowRecovery.map(\.id) == [aws.id])
    #expect(health.noRecovery.isEmpty)
    #expect(health.backup == .stale(days: 40))
    #expect(health.count == 4 && health.important == 2)

    #expect(lib.archiveDuplicateCopies(health.duplicates[0]) == 1 && b.archived && !a.archived)
    lib.archiveExpired()
    aws.recoveryUsed = 0
    health = lib.health(backupEnabled: true, lastBackup: now, now: now)
    #expect(health.isHealthy)

    #expect(lib.health(backupEnabled: false, lastBackup: now).backup == .off)
    #expect(lib.health(backupEnabled: true, lastBackup: nil).backup == .never)
    #expect(lib.health(backupEnabled: true, lastBackup: now, backupError: "pasta sumiu").backup == .failing("pasta sumiu"))
}

@Test @MainActor func noRecoveryCodesCanBeDismissedAndReset() throws {
    let lib = try library()
    let slack = try lib.add(OTPAccount(issuer: "Slack", name: "x", secret: Data(repeating: 4, count: 10)), to: lib.groups()[0])
    #expect(lib.health(backupEnabled: true, lastBackup: .now).noRecovery.map(\.id) == [slack.id])
    lib.setNoRecoveryCodes(slack, true)
    #expect(lib.health(backupEnabled: true, lastBackup: .now).isHealthy)
    #expect(lib.resetNoRecoveryCodes() == 1)
    #expect(lib.health(backupEnabled: true, lastBackup: .now).noRecovery.count == 1)
}
