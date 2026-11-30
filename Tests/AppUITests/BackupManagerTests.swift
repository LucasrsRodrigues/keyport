import Foundation
import OTPKit
import SwiftData
import Testing
import Vault
@testable import AppUI

@Test @MainActor func automaticBackupWritesAndPrunes() async throws {
    let defaults = UserDefaults(suiteName: "keyport.tests.\(UUID().uuidString)")!
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("keyport-backup-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let services = AppServices(container: try LibraryStore.makeContainer(inMemory: true), vault: InMemoryVault(), authenticator: FakeAuthenticator())
    services.library.ensureDefaultGroups()
    _ = try services.library.add(OTPAccount(issuer: "GitHub", name: "x", secret: Data(repeating: 7, count: 10)), to: services.library.groups()[0])
    let backup = BackupManager(services: services, defaults: defaults)

    #expect(!(await backup.runNow()))           // sem pasta
    defaults.set(folder.path, forKey: AppSettings.backupFolder)
    #expect(!(await backup.runNow()))           // sem senha
    #expect(backup.lastError == "Defina a senha do backup.")
    #expect(throws: BackupError.weakPassword) { try backup.setAutoPassword("curta") }
    try backup.setAutoPassword("senha-longa-123")
    defaults.set(2, forKey: AppSettings.backupKeep)

    for _ in 0..<3 {
        #expect(await backup.runNow())
        try await Task.sleep(for: .milliseconds(1100)) // nome do arquivo tem segundos
    }
    let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
    #expect(files.count == 2)                    // manteve só os 2 mais novos
    #expect(backup.lastCount == 1 && backup.lastBackup != nil)
    let payload = try BackupCrypto.open(try Data(contentsOf: files[0]), password: "senha-longa-123")
    #expect(payload.accounts.map(\.issuer) == ["GitHub"])
}
