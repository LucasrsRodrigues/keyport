import Foundation
import OTPKit
import SwiftData

// Metadados das contas. Segredos (semente do MFA, senha, códigos de recuperação) NUNCA ficam aqui:
// a conta guarda só referências para itens do Keychain (ver SecretVault).
//
// Compatível com CloudKit (sync na v2): sem @Attribute(.unique), todas as propriedades com valor
// padrão e relacionamentos opcionais. Campos das ondas seguintes já existem para evitar migração.

@Model
public final class GroupRecord {
    public var id: UUID = UUID()
    public var name: String = ""
    /// `GroupColor.rawValue` (DesignSystem).
    public var colorName: String = "blue"
    /// SF Symbol do grupo.
    public var iconName: String = "folder"
    public var order: Int = 0
    public var createdAt: Date = Date()

    // Onda 5 — proteção e visibilidade.
    /// `GroupProtection.rawValue`.
    public var protection: String = GroupProtection.none.rawValue
    public var showInMenuBar: Bool = true
    public var showInSpotlight: Bool = true
    public var blurCodesUntilHover: Bool = false
    // Onda 9 — validade padrão das contas novas (0 = sem validade).
    public var defaultValidityDays: Int = 0

    @Relationship(deleteRule: .nullify, inverse: \AccountRecord.group)
    public var accounts: [AccountRecord]? = []

    public init(name: String, colorName: String = "blue", iconName: String = "folder", order: Int = 0) {
        self.name = name
        self.colorName = colorName
        self.iconName = iconName
        self.order = order
    }

    public var activeAccounts: [AccountRecord] {
        (accounts ?? []).filter { !$0.archived }
    }
}

public enum GroupProtection: String, CaseIterable, Sendable {
    case none
    case oncePerSession
    case everyCopy
}

@Model
public final class AccountRecord {
    public var id: UUID = UUID()
    /// Serviço (GitHub, AWS…). Pode ser vazio.
    public var issuer: String = ""
    /// Conta dentro do serviço (e-mail, usuário…).
    public var name: String = ""
    /// "totp", "hotp" ou "steam".
    public var kind: String = "totp"
    public var algorithm: String = OTPAlgorithm.sha1.rawValue
    public var digits: Int = 6
    public var period: Int = 30
    /// Contador do HOTP (avança a cada cópia).
    public var counter: Int64 = 0
    /// Referência da semente no Keychain.
    public var secretRef: String = ""
    public var order: Int = 0
    public var createdAt: Date = Date()
    public var lastUsedAt: Date?

    // Onda 3 — credenciais opcionais, favoritos, arquivar.
    public var isFavorite: Bool = false
    public var archived: Bool = false
    public var email: String = ""
    public var url: String = ""
    public var notes: String = ""
    public var passwordRef: String?
    public var recoveryRef: String?
    /// Contagem dos códigos de recuperação (não é segredo): mostra “restam N” sem pedir Touch ID.
    public var recoveryTotal: Int = 0
    public var recoveryUsed: Int = 0

    // Onda 9 — contas de teste: cliente/projeto e validade.
    public var client: String = ""
    public var expiresAt: Date?

    // Onda 10 — Saúde do cofre: o serviço não oferece códigos de recuperação (“Não tem”).
    public var noRecoveryCodes: Bool = false

    public var hasPassword: Bool { passwordRef != nil }
    public var recoveryRemaining: Int { max(0, recoveryTotal - recoveryUsed) }

    public func expiry(at date: Date = .now) -> Expiry { Expiry(expiresAt: expiresAt, now: date) }

    public var group: GroupRecord?

    public init(issuer: String, name: String, secretRef: String, group: GroupRecord?) {
        self.issuer = issuer
        self.name = name
        self.secretRef = secretRef
        self.group = group
    }

    /// Título da linha: o serviço; se não houver, o nome da conta.
    public var title: String { issuer.isEmpty ? name : issuer }
    /// Subtítulo: a conta (vazio quando já é o título).
    public var subtitle: String { issuer.isEmpty ? "" : name }

    public var otpKind: OTPKind {
        switch kind {
        case "hotp": .hotp(counter: UInt64(max(0, counter)))
        case "steam": .steam
        default: .totp(period: period)
        }
    }

    /// Copia os parâmetros (não o segredo) de um `OTPAccount`.
    public func apply(_ account: OTPAccount) {
        issuer = account.issuer ?? ""
        name = account.name
        algorithm = account.algorithm.rawValue
        digits = account.digits
        switch account.kind {
        case .totp(let p): kind = "totp"; period = p
        case .hotp(let c): kind = "hotp"; counter = Int64(c)
        case .steam: kind = "steam"; period = 30
        }
    }

    public func otpAccount(secret: Data) -> OTPAccount {
        OTPAccount(issuer: issuer.isEmpty ? nil : issuer, name: name, secret: secret,
                   algorithm: OTPAlgorithm(rawValue: algorithm) ?? .sha1, digits: digits, kind: otpKind)
    }
}

/// Situação da validade de uma conta de teste (Figma 03 / 04 [5]): aviso 7 dias antes.
public enum Expiry: Equatable, Sendable {
    case none
    case valid(days: Int)
    case soon(days: Int)
    case expired

    public static let warningDays = 7

    public init(expiresAt: Date?, now: Date, calendar: Calendar = .current) {
        guard let expiresAt else { self = .none; return }
        if expiresAt <= now { self = .expired; return }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: expiresAt)).day ?? 0
        self = days <= Self.warningDays ? .soon(days: days) : .valid(days: days)
    }

    public var isExpired: Bool { self == .expired }

    /// Texto curto para a linha (“vence hoje”, “vence em 3 d”, “vencida”).
    public var badge: String? {
        switch self {
        case .none, .valid: nil
        case .soon(let d): d == 0 ? "vence hoje" : d == 1 ? "vence amanhã" : "vence em \(d) d"
        case .expired: "vencida"
        }
    }
}

public enum LibraryStore {
    public static let schema = Schema([GroupRecord.self, AccountRecord.self])

    public static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        if inMemory {
            return try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        let folder = URL.applicationSupportDirectory.appendingPathComponent("Keyport", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let config = ModelConfiguration(schema: schema, url: folder.appendingPathComponent("Library.store"))
        return try ModelContainer(for: schema, configurations: config)
    }
}
