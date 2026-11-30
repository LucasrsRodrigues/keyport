import Foundation

/// Saúde do cofre (Figma 11): alertas calculados localmente a partir das contas e do backup.
@MainActor
public struct VaultHealth {
    public enum BackupIssue: Equatable, Sendable {
        case off
        case never
        case stale(days: Int)
        case failing(String)
    }

    /// Backup com mais de 30 dias conta como atrasado.
    public static let staleBackupDays = 30
    /// Recuperação com 2 ou menos códigos restantes.
    public static let lowRecoveryThreshold = 2

    public var expired: [AccountRecord] = []
    /// Contas com o mesmo segredo (cada grupo tem 2 ou mais).
    public var duplicates: [[AccountRecord]] = []
    public var lowRecovery: [AccountRecord] = []
    public var noRecovery: [AccountRecord] = []
    public var backup: BackupIssue?

    public init() {}

    /// Itens com alerta (contagem da barra lateral).
    public var count: Int { expired.count + duplicates.count + lowRecovery.count + noRecovery.count + (backup == nil ? 0 : 1) }
    /// Importantes: vencidas e backup.
    public var important: Int { expired.count + (backup == nil ? 0 : 1) }
    public var isHealthy: Bool { count == 0 }

    /// Calcula a partir das contas não arquivadas. `secret` devolve a semente (nil se ilegível).
    public static func compute(accounts: [AccountRecord], secret: (AccountRecord) -> Data?, backupEnabled: Bool,
                               lastBackup: Date?, backupError: String? = nil, now: Date = .now) -> VaultHealth {
        var health = VaultHealth()
        let active = Library.sorted(accounts.filter { !$0.archived })
        health.expired = active.filter { $0.expiry(at: now).isExpired }
        health.lowRecovery = active.filter { $0.recoveryTotal > 0 && $0.recoveryRemaining <= lowRecoveryThreshold }
        health.noRecovery = active.filter { $0.recoveryTotal == 0 && !$0.noRecoveryCodes }

        var bySecret: [Data: [AccountRecord]] = [:]
        var order: [Data] = []
        for record in active {
            guard let key = secret(record) else { continue }
            if bySecret[key] == nil { order.append(key) }
            bySecret[key, default: []].append(record)
        }
        health.duplicates = order.compactMap { bySecret[$0] }.filter { $0.count > 1 }

        if !backupEnabled {
            health.backup = .off
        } else if let backupError {
            health.backup = .failing(backupError)
        } else if let lastBackup {
            let days = Int(now.timeIntervalSince(lastBackup) / 86_400)
            if days > staleBackupDays { health.backup = .stale(days: days) }
        } else {
            health.backup = .never
        }
        return health
    }
}

extension Library {
    /// Saúde do cofre com as sementes do cofre (lidas sem pedir presença: ficam no cache da sessão).
    public func health(backupEnabled: Bool, lastBackup: Date?, backupError: String? = nil, now: Date = .now) -> VaultHealth {
        VaultHealth.compute(accounts: allAccounts(), secret: { try? self.otp(for: $0).secret },
                            backupEnabled: backupEnabled, lastBackup: lastBackup, backupError: backupError, now: now)
    }

    /// “Arquivar cópia”: arquiva as cópias mais novas e mantém a mais antiga.
    @discardableResult
    public func archiveDuplicateCopies(_ copies: [AccountRecord]) -> Int {
        let newer = copies.sorted { $0.createdAt < $1.createdAt }.dropFirst()
        for record in newer { record.archived = true }
        if !newer.isEmpty { try? context.save() }
        return newer.count
    }

    public func setNoRecoveryCodes(_ record: AccountRecord, _ value: Bool) {
        record.noRecoveryCodes = value
        try? context.save()
    }

    /// Ajustes → Geral: volta a avisar das contas marcadas “Não tem”.
    @discardableResult
    public func resetNoRecoveryCodes() -> Int {
        let marked = allAccounts().filter(\.noRecoveryCodes)
        for record in marked { record.noRecoveryCodes = false }
        if !marked.isEmpty { try? context.save() }
        return marked.count
    }
}
