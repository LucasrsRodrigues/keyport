import AppKit
import Foundation
import Observation
import SwiftData
import Vault

extension AppSettings {
    public static let backupAuto = "backup.auto"
    public static let backupFolder = "backup.folder"
    /// "daily", "weekly" ou "onChange".
    public static let backupFrequency = "backup.frequency"
    public static let backupKeep = "backup.keep"
    static let backupPasswordRef = "backup.passwordRef"
    static let backupLastDate = "backup.lastDate"
    static let backupLastCount = "backup.lastCount"
}

/// Exportar, restaurar e backup automático cifrado (Figma 09, Backup). Formato em `BackupCrypto`.
@MainActor
@Observable
public final class BackupManager {
    @ObservationIgnored private let services: AppServices
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var debounce: Task<Void, Never>?
    @ObservationIgnored private var saveObserver: NSObjectProtocol?
    public private(set) var lastBackup: Date?
    public private(set) var lastCount = 0
    public private(set) var lastError: String?
    public private(set) var running = false

    init(services: AppServices, defaults: UserDefaults = .standard) {
        self.services = services
        self.defaults = defaults
        lastBackup = defaults.object(forKey: AppSettings.backupLastDate) as? Date
        lastCount = defaults.integer(forKey: AppSettings.backupLastCount)
    }

    var library: Library { services.library }

    // MARK: Senha do backup automático (no Keychain, sem presença: o backup roda sozinho)

    public var hasAutoPassword: Bool { defaults.string(forKey: AppSettings.backupPasswordRef) != nil }

    public func setAutoPassword(_ password: String) throws {
        guard password.count >= BackupCrypto.minimumPasswordLength else { throw BackupError.weakPassword }
        let data = Data(password.utf8)
        if let ref = defaults.string(forKey: AppSettings.backupPasswordRef) {
            try library.vault.update(data, ref: ref)
        } else {
            let ref = try library.vault.store(data, label: "senha do backup automático", requireUserPresence: false)
            defaults.set(ref, forKey: AppSettings.backupPasswordRef)
        }
    }

    private func autoPassword() throws -> String? {
        guard let ref = defaults.string(forKey: AppSettings.backupPasswordRef) else { return nil }
        return String(decoding: try library.vault.readSkippingPresence(ref: ref), as: UTF8.self)
    }

    // MARK: Exportar e restaurar (pedem Touch ID)

    /// Exporta tudo (ou um grupo) para `url`. Pede Touch ID antes de ler os segredos.
    public func export(to url: URL, password: String, group: GroupRecord? = nil) async throws {
        guard password.count >= BackupCrypto.minimumPasswordLength else { throw BackupError.weakPassword }
        guard await services.authenticator.authenticate(reason: "exportar o backup do Keyport") else { throw VaultError.authenticationFailed }
        let payload = try library.makeBackup(group: group)
        let data = try await Task.detached(priority: .userInitiated) { try BackupCrypto.seal(payload, password: password) }.value
        try data.write(to: url, options: .atomic)
    }

    public func restore(from url: URL, password: String) async throws -> Library.RestoreSummary {
        let data = try Data(contentsOf: url)
        let payload = try await Task.detached(priority: .userInitiated) { try BackupCrypto.open(data, password: password) }.value
        return try library.restore(payload)
    }

    // MARK: Automático

    public func start() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.runIfDue() }
        }
        saveObserver = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleAfterChange() }
        }
        runIfDue()
    }

    private var interval: TimeInterval? {
        switch defaults.string(forKey: AppSettings.backupFrequency) ?? "daily" {
        case "weekly": 7 * 86_400
        case "onChange": nil
        default: 86_400
        }
    }

    func runIfDue() {
        guard defaults.bool(forKey: AppSettings.backupAuto), let interval else { return }
        if let lastBackup, Date().timeIntervalSince(lastBackup) < interval { return }
        Task { await runNow() }
    }

    /// “Ao alterar”: espera 1 min sem mudanças antes de gravar.
    private func scheduleAfterChange() {
        guard defaults.bool(forKey: AppSettings.backupAuto), defaults.string(forKey: AppSettings.backupFrequency) == "onChange", !running else { return }
        debounce?.cancel()
        debounce = Task {
            try? await Task.sleep(for: .seconds(60))
            guard !Task.isCancelled else { return }
            await runNow()
        }
    }

    /// Grava agora na pasta configurada e apaga os mais antigos além do limite.
    @discardableResult
    public func runNow() async -> Bool {
        guard !running else { return false }
        guard let folder = defaults.string(forKey: AppSettings.backupFolder).map({ URL(fileURLWithPath: $0, isDirectory: true) }) else {
            lastError = "Escolha a pasta do backup."; return false
        }
        running = true
        defer { running = false }
        do {
            guard let password = try autoPassword() else { lastError = "Defina a senha do backup."; return false }
            let payload = try library.makeBackup()
            let data = try await Task.detached(priority: .utility) { try BackupCrypto.seal(payload, password: password) }.value
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let stamp = Date().formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)", timeZone: .current, calendar: .current))
            try data.write(to: folder.appendingPathComponent("Keyport \(stamp).\(BackupCrypto.fileExtension)"), options: .atomic)
            prune(folder)
            lastBackup = .now
            lastCount = payload.accounts.count
            lastError = nil
            defaults.set(lastBackup, forKey: AppSettings.backupLastDate)
            defaults.set(lastCount, forKey: AppSettings.backupLastCount)
            return true
        } catch {
            lastError = "\(error)"
            return false
        }
    }

    private func prune(_ folder: URL) {
        let keep = max(1, defaults.object(forKey: AppSettings.backupKeep) as? Int ?? 10)
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == BackupCrypto.fileExtension && $0.lastPathComponent.hasPrefix("Keyport ") }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for old in files.dropFirst(keep) { try? FileManager.default.removeItem(at: old) }
    }
}
