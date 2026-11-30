import AppKit
import Foundation
import OTPKit
import SwiftData
import Testing
import Vault
@testable import AppUI

@Test @MainActor func sequencePlan() {
    #expect(SequenceController.plan(email: "a@b.c", hasPassword: true).map(\.label) == ["E-mail", "Senha", "Código"])
    #expect(SequenceController.plan(email: "", hasPassword: true).map(\.label) == ["Senha", "Código"])
    #expect(SequenceController.plan(email: "a@b.c", hasPassword: false).map(\.label) == ["E-mail", "Código"])
    #expect(SequenceController.plan(email: "", hasPassword: false).map(\.field) == [.code])
}

@Test @MainActor func sequenceCopiesEachStepAndEnds() async throws {
    let services = AppServices(container: try LibraryStore.makeContainer(inMemory: true), vault: InMemoryVault(), authenticator: FakeAuthenticator())
    services.library.ensureDefaultGroups()
    let otp = OTPAccount(issuer: "Acme", name: "qa", secret: Data(repeating: 5, count: 10))
    let record = try services.library.add(otp, to: services.library.groups()[0])
    record.email = "qa@acme.test"
    try services.library.setPassword("s3nh@", for: record)

    let sequence = services.sequence
    await sequence.start(record)
    #expect(sequence.isActive && sequence.index == 0)
    #expect(NSPasteboard.general.string(forType: .string) == "qa@acme.test")
    sequence.advance()
    #expect(NSPasteboard.general.string(forType: .string) == "s3nh@")
    sequence.advance()
    let code = try #require(NSPasteboard.general.string(forType: .string))
    #expect(code.count == 6 && code.allSatisfy(\.isNumber))
    sequence.advance()
    #expect(!sequence.isActive)
    // Ao terminar, limpa o que a sequência deixou na área de transferência.
    #expect(NSPasteboard.general.string(forType: .string) == nil)
}
