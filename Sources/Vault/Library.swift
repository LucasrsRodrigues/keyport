import Foundation
import OTPKit
import SwiftData

public enum LibraryError: Error, Equatable, CustomStringConvertible {
    case groupNotEmpty(count: Int)
    case lastGroup
    case sameGroup

    public var description: String {
        switch self {
        case .groupNotEmpty(let n): "o grupo tem \(n) conta(s); escolha para onde movê-las"
        case .lastGroup: "é preciso ter pelo menos um grupo"
        case .sameGroup: "escolha outro grupo de destino"
        }
    }
}

/// Operações sobre a biblioteca (SwiftData + cofre). Tudo no MainActor, como o contexto do SwiftUI.
@MainActor
public final class Library {
    public let context: ModelContext
    public let vault: any SecretVault
    /// Sementes já lidas nesta sessão do app (evita ler o Keychain a cada segundo).
    /// Na Onda 5 a proteção por grupo decide quando isso pode ser usado.
    private var secretCache: [String: Data] = [:]

    public init(context: ModelContext, vault: any SecretVault) {
        self.context = context
        self.vault = vault
    }

    // MARK: Grupos

    public func groups() -> [GroupRecord] {
        (try? context.fetch(FetchDescriptor<GroupRecord>(sortBy: [SortDescriptor(\.order), SortDescriptor(\.createdAt)]))) ?? []
    }

    /// Primeira abertura: “Empresa” e “Pessoal”, como no Figma.
    public func ensureDefaultGroups() {
        guard groups().isEmpty else { return }
        context.insert(GroupRecord(name: "Empresa", colorName: "blue", iconName: "building.2", order: 0))
        context.insert(GroupRecord(name: "Pessoal", colorName: "green", iconName: "person", order: 1))
        try? context.save()
    }

    @discardableResult
    public func addGroup(name: String, colorName: String, iconName: String) -> GroupRecord {
        let order = (groups().map(\.order).max() ?? -1) + 1
        let group = GroupRecord(name: name.trimmingCharacters(in: .whitespaces), colorName: colorName, iconName: iconName, order: order)
        context.insert(group)
        try? context.save()
        return group
    }

    /// Exclui o grupo. Se tiver contas, elas vão para `moveTo` (obrigatório nesse caso).
    public func deleteGroup(_ group: GroupRecord, moveTo destination: GroupRecord?) throws {
        let all = groups()
        guard all.count > 1 else { throw LibraryError.lastGroup }
        let accounts = group.accounts ?? []
        if !accounts.isEmpty {
            guard let destination else { throw LibraryError.groupNotEmpty(count: accounts.count) }
            guard destination.id != group.id else { throw LibraryError.sameGroup }
            for account in accounts { account.group = destination }
        }
        context.delete(group)
        try context.save()
    }

    // MARK: Contas

    public func accounts(in group: GroupRecord? = nil) -> [AccountRecord] {
        let all = (try? context.fetch(FetchDescriptor<AccountRecord>())) ?? []
        return Self.sorted(all.filter { !$0.archived && (group == nil || $0.group?.id == group?.id) })
    }

    /// Ordem de exibição: grupo (ordem da sidebar), depois a ordem dentro do grupo.
    public static func sorted(_ records: [AccountRecord]) -> [AccountRecord] {
        records.sorted {
            let (g0, g1) = ($0.group?.order ?? .max, $1.group?.order ?? .max)
            if g0 != g1 { return g0 < g1 }
            if $0.order != $1.order { return $0.order < $1.order }
            return $0.createdAt < $1.createdAt
        }
    }

    /// Guarda a semente no Keychain e cria a conta no grupo.
    @discardableResult
    public func add(_ otp: OTPAccount, to group: GroupRecord) throws -> AccountRecord {
        let label = [otp.issuer, otp.name].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        let ref = try vault.store(otp.secret, label: label.isEmpty ? "conta" : label, requireUserPresence: false)
        let record = AccountRecord(issuer: "", name: "", secretRef: ref, group: group)
        record.apply(otp)
        record.order = (accounts(in: group).map(\.order).max() ?? -1) + 1
        if group.defaultValidityDays > 0 {
            record.expiresAt = Calendar.current.date(byAdding: .day, value: group.defaultValidityDays, to: .now)
        }
        context.insert(record)
        do {
            try context.save()
        } catch {
            try? vault.delete(ref: ref)
            throw error
        }
        secretCache[ref] = otp.secret
        return record
    }

    /// A conta completa (com a semente) para gerar códigos.
    public func otp(for record: AccountRecord) throws -> OTPAccount {
        if let cached = secretCache[record.secretRef] { return record.otpAccount(secret: cached) }
        let secret = try vault.read(ref: record.secretRef, reason: "mostrar o código de \(record.title)")
        secretCache[record.secretRef] = secret
        return record.otpAccount(secret: secret)
    }

    /// Valor a copiar agora. TOTP: nos últimos `nextThreshold` segundos copia o próximo código.
    /// HOTP: gera o código do contador atual e avança o contador.
    public func codeToCopy(for record: AccountRecord, at date: Date = .now, nextThreshold: Int = 5) throws -> (code: String, isNext: Bool) {
        let otp = try otp(for: record)
        record.lastUsedAt = date
        if case .hotp = otp.kind {
            let code = otp.code(at: date)
            record.counter += 1
            try? context.save()
            return (code, false)
        }
        try? context.save()
        if let remaining = otp.secondsRemaining(at: date), remaining <= nextThreshold, let next = otp.nextCode(at: date) {
            return (next, true)
        }
        return (otp.code(at: date), false)
    }

    /// Conta já cadastrada (inclusive arquivada) com a mesma semente, para avisar de duplicada.
    public func findDuplicate(secret: Data) -> AccountRecord? {
        let all = (try? context.fetch(FetchDescriptor<AccountRecord>())) ?? []
        return all.first { (try? otp(for: $0).secret) == secret }
    }

    public func move(_ record: AccountRecord, to group: GroupRecord) {
        record.group = group
        try? context.save()
    }

    public func delete(_ record: AccountRecord) throws {
        for ref in [record.secretRef, record.passwordRef, record.recoveryRef].compactMap({ $0 }) where !ref.isEmpty {
            try vault.delete(ref: ref)
            secretCache[ref] = nil
        }
        context.delete(record)
        try context.save()
    }

    // MARK: Onda 3 — favoritos, arquivo, credenciais

    /// Marca uso (cópia de e-mail/senha também conta para “Recentes”).
    public func markUsed(_ record: AccountRecord, at date: Date = .now) {
        record.lastUsedAt = date
        try? context.save()
    }

    public func setFavorite(_ record: AccountRecord, _ value: Bool) {
        record.isFavorite = value
        try? context.save()
    }

    public func setArchived(_ record: AccountRecord, _ value: Bool) {
        record.archived = value
        try? context.save()
    }

    /// Todas as contas, inclusive arquivadas, na ordem de exibição.
    public func allAccounts() -> [AccountRecord] {
        Self.sorted((try? context.fetch(FetchDescriptor<AccountRecord>())) ?? [])
    }

    /// Grava (ou apaga, com nil/vazio) a senha opcional da conta. Fica no Keychain e sempre pede Touch ID para ler.
    public func setPassword(_ password: String?, for record: AccountRecord) throws {
        let value = password ?? ""
        if value.isEmpty {
            if let ref = record.passwordRef { try vault.delete(ref: ref) }
            record.passwordRef = nil
        } else if let ref = record.passwordRef {
            try vault.update(Data(value.utf8), ref: ref)
        } else {
            record.passwordRef = try vault.store(Data(value.utf8), label: "senha de \(record.title)", requireUserPresence: true)
        }
        try context.save()
    }

    /// Lê a senha (pede Touch ID). Roda fora do MainActor para o prompt não travar a interface.
    public func password(for record: AccountRecord) async throws -> String? {
        guard let ref = record.passwordRef else { return nil }
        let vault = self.vault, reason = "mostrar a senha de \(record.title)"
        let data = try await Task.detached { try vault.read(ref: ref, reason: reason) }.value
        return String(decoding: data, as: UTF8.self)
    }

    /// Substitui os códigos de recuperação (lista vazia apaga). Pede Touch ID para ler, nunca para gravar.
    public func setRecoveryCodes(_ codes: [RecoveryCode], for record: AccountRecord) throws {
        if codes.isEmpty {
            if let ref = record.recoveryRef { try vault.delete(ref: ref) }
            record.recoveryRef = nil
        } else {
            let data = try JSONEncoder().encode(codes)
            if let ref = record.recoveryRef {
                try vault.update(data, ref: ref)
            } else {
                record.recoveryRef = try vault.store(data, label: "códigos de recuperação de \(record.title)", requireUserPresence: true)
            }
        }
        record.recoveryTotal = codes.count
        record.recoveryUsed = codes.filter(\.isUsed).count
        try context.save()
    }

    public func recoveryCodes(for record: AccountRecord) async throws -> [RecoveryCode] {
        guard let ref = record.recoveryRef else { return [] }
        let vault = self.vault, reason = "ver os códigos de recuperação de \(record.title)"
        let data = try await Task.detached { try vault.read(ref: ref, reason: reason) }.value
        return try JSONDecoder().decode([RecoveryCode].self, from: data)
    }

    // MARK: Onda 5 — backup

    public struct RestoreSummary: Equatable, Sendable {
        public var added = 0
        public var skippedDuplicates = 0
        public var groupsCreated = 0
        public var invalid = 0
    }

    /// Monta o backup (com segredos). Lê sem pedir presença: chame só depois de autenticar o usuário
    /// ou no backup automático. `group` limita a um grupo (“Exportar grupo”).
    public func makeBackup(group only: GroupRecord? = nil) throws -> BackupPayload {
        let groups = groups().filter { only == nil || $0.id == only?.id }
        let ids = Set(groups.map(\.id))
        var accounts: [BackupPayload.Account] = []
        for record in allAccounts() where only == nil || ids.contains(record.group?.id ?? UUID()) {
            let secret = try vault.readSkippingPresence(ref: record.secretRef)
            let password = try record.passwordRef.map { String(decoding: try vault.readSkippingPresence(ref: $0), as: UTF8.self) }
            let recovery = try record.recoveryRef.map { try JSONDecoder().decode([RecoveryCode].self, from: try vault.readSkippingPresence(ref: $0)) }
            accounts.append(BackupPayload.Account(
                id: record.id, groupID: record.group?.id, uri: record.otpAccount(secret: secret).uri,
                issuer: record.issuer, name: record.name, email: record.email, url: record.url, notes: record.notes,
                password: password, recoveryCodes: recovery, isFavorite: record.isFavorite, archived: record.archived,
                order: record.order, createdAt: record.createdAt, client: record.client, expiresAt: record.expiresAt))
        }
        let backupGroups = groups.map {
            BackupPayload.Group(id: $0.id, name: $0.name, colorName: $0.colorName, iconName: $0.iconName, order: $0.order,
                                protection: $0.protection, showInMenuBar: $0.showInMenuBar, showInSpotlight: $0.showInSpotlight,
                                blurCodesUntilHover: $0.blurCodesUntilHover, defaultValidityDays: $0.defaultValidityDays)
        }
        return BackupPayload(groups: backupGroups, accounts: accounts)
    }

    /// Restaura: grupos casam por id ou nome (senão são criados); contas com segredo já existente são puladas.
    public func restore(_ payload: BackupPayload) throws -> RestoreSummary {
        var summary = RestoreSummary()
        var groupMap: [UUID: GroupRecord] = [:]
        for g in payload.groups.sorted(by: { $0.order < $1.order }) {
            if let existing = groups().first(where: { $0.id == g.id || $0.name.caseInsensitiveCompare(g.name) == .orderedSame }) {
                groupMap[g.id] = existing
            } else {
                let created = addGroup(name: g.name, colorName: g.colorName, iconName: g.iconName)
                created.protection = g.protection
                created.showInMenuBar = g.showInMenuBar
                created.showInSpotlight = g.showInSpotlight
                created.blurCodesUntilHover = g.blurCodesUntilHover
                created.defaultValidityDays = g.defaultValidityDays ?? 0
                groupMap[g.id] = created
                summary.groupsCreated += 1
            }
        }
        ensureDefaultGroups()
        for a in payload.accounts {
            guard var otp = try? OTPAccount(uri: a.uri) else { summary.invalid += 1; continue }
            if findDuplicate(secret: otp.secret) != nil { summary.skippedDuplicates += 1; continue }
            otp.issuer = a.issuer.isEmpty ? nil : a.issuer
            otp.name = a.name
            guard let group = a.groupID.flatMap({ groupMap[$0] }) ?? groups().first else { continue }
            let record = try add(otp, to: group)
            record.email = a.email
            record.url = a.url
            record.notes = a.notes
            record.isFavorite = a.isFavorite
            record.archived = a.archived
            record.createdAt = a.createdAt
            record.client = a.client ?? ""
            record.expiresAt = a.expiresAt
            if let password = a.password, !password.isEmpty { try setPassword(password, for: record) }
            if let codes = a.recoveryCodes, !codes.isEmpty { try setRecoveryCodes(codes, for: record) }
            summary.added += 1
        }
        try context.save()
        return summary
    }

    /// Contas de teste vencidas (fora do arquivo).
    public func expiredAccounts(at date: Date = .now) -> [AccountRecord] {
        allAccounts().filter { !$0.archived && $0.expiry(at: date).isExpired }
    }

    /// Arquiva as contas vencidas (todas ou só as indicadas). Devolve quantas foram arquivadas.
    @discardableResult
    public func archiveExpired(_ records: [AccountRecord]? = nil, at date: Date = .now) -> Int {
        let targets = (records ?? allAccounts()).filter { !$0.archived && $0.expiry(at: date).isExpired }
        for record in targets { record.archived = true }
        if !targets.isEmpty { try? context.save() }
        return targets.count
    }

    /// Esquece as sementes lidas (bloqueio do app, Onda 5).
    public func forgetSecrets() { secretCache.removeAll() }
}
