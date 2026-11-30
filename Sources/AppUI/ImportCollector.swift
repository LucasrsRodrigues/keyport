import Foundation
import Importers
import OTPKit

/// Junta o que foi lido para a importação (Figma 06a): lotes da exportação do Google, QRs avulsos,
/// duplicadas (mesmo segredo, no cofre ou na própria leitura) e contas ignoradas. Lógica pura, testável.
public struct ImportCollector: Sendable {
    public struct Item: Identifiable, Sendable, Equatable {
        public let id = UUID()
        public var account: OTPAccount
        public var include: Bool
        public var groupID: UUID?
        /// Título da conta que já existe no Keyport com o mesmo segredo.
        public var duplicateOf: String?
        /// Credenciais que vieram junto (Bitwarden, 1Password) e notas.
        public var email = ""
        public var password: String?
        public var url = ""
        public var notes = ""
        public var hasCredentials: Bool { !email.isEmpty || password != nil }
    }

    public enum Outcome: Equatable, Sendable {
        case migration(added: Int, batch: Int, of: Int)
        case single(added: Bool)
        case alreadyRead
        case notMFA
        case invalid(String)
    }

    public private(set) var items: [Item] = []
    public private(set) var skipped: [String] = []
    /// Lotes lidos por exportação (batch_id → índices).
    private var batches: [Int: (size: Int, seen: Set<Int>)] = [:]

    public init() {}

    public var selectedCount: Int { items.filter(\.include).count }

    /// "Falta o lote 2 de 3" ou nil quando todas as exportações estão completas.
    public var missingBatches: String? {
        for (_, batch) in batches.sorted(by: { $0.key < $1.key }) where batch.seen.count < batch.size {
            let missing = (0..<batch.size).filter { !batch.seen.contains($0) }.map { String($0 + 1) }
            return "Falta\(missing.count > 1 ? "m os lotes" : " o lote") \(missing.joined(separator: ", ")) de \(batch.size) — leia o próximo QR no celular."
        }
        return nil
    }

    public var batchSummary: String? {
        guard !batches.isEmpty else { return nil }
        let read = batches.values.reduce(0) { $0 + $1.seen.count }
        let total = batches.values.reduce(0) { $0 + $1.size }
        return "\(read) de \(total) QR de exportação lido\(read == 1 ? "" : "s")"
    }

    /// Lê um texto de QR. `existing` devolve o título da conta já cadastrada com aquele segredo.
    public mutating func ingest(_ payload: String, defaultGroup: UUID?, existing: (Data) -> String?) -> Outcome {
        let lower = payload.lowercased()
        if lower.hasPrefix("otpauth-migration://") {
            let batch: GoogleMigration.Batch
            do { batch = try GoogleMigration.decode(uri: payload) } catch { return .invalid("QR de exportação do Google ilegível") }
            var entry = batches[batch.batchID] ?? (size: max(1, batch.batchSize), seen: [])
            if entry.seen.contains(batch.batchIndex) { return .alreadyRead }
            entry.seen.insert(batch.batchIndex)
            batches[batch.batchID] = entry
            var added = 0
            for account in batch.accounts where append(account, defaultGroup: defaultGroup, existing: existing) { added += 1 }
            skipped += batch.skipped
            return .migration(added: added, batch: batch.batchIndex + 1, of: entry.size)
        }
        if lower.hasPrefix("otpauth://") {
            do {
                let account = try OTPAccount(uri: payload)
                return .single(added: append(account, defaultGroup: defaultGroup, existing: existing))
            } catch {
                return .invalid("Link otpauth:// inválido")
            }
        }
        return .notMFA
    }

    /// Junta o que foi lido de um arquivo de outro app. Devolve quantas contas novas entraram na lista.
    @discardableResult
    public mutating func ingest(_ result: ImportResult, defaultGroup: UUID?, existing: (Data) -> String?) -> Int {
        var added = 0
        for imported in result.accounts where append(imported.otp, defaultGroup: defaultGroup, existing: existing, extras: imported) { added += 1 }
        skipped += result.skipped
        return added
    }

    /// Adiciona se o segredo ainda não estiver na lista; duplicada do cofre entra desmarcada.
    private mutating func append(_ account: OTPAccount, defaultGroup: UUID?, existing: (Data) -> String?, extras: ImportedAccount? = nil) -> Bool {
        guard !items.contains(where: { $0.account.secret == account.secret && $0.account.kind.period == account.kind.period }) else { return false }
        let duplicate = existing(account.secret)
        var item = Item(account: account, include: duplicate == nil, groupID: defaultGroup, duplicateOf: duplicate)
        if let extras {
            item.email = extras.email
            item.password = extras.password
            item.url = extras.url
            item.notes = extras.notes
        }
        items.append(item)
        return true
    }

    public mutating func setInclude(_ id: UUID, _ include: Bool) {
        if let i = items.firstIndex(where: { $0.id == id }) { items[i].include = include }
    }

    public mutating func setGroup(_ id: UUID, _ group: UUID?) {
        if let i = items.firstIndex(where: { $0.id == id }) { items[i].groupID = group }
    }

    /// Troca o grupo de todas as contas que ainda estavam no grupo padrão anterior.
    public mutating func changeDefaultGroup(from old: UUID?, to new: UUID?) {
        for i in items.indices where items[i].groupID == old { items[i].groupID = new }
    }
}
