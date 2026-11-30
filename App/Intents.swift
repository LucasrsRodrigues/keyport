import AppIntents
import AppUI
import CoreSpotlight
import Foundation

// Ações do Keyport no Spotlight (⌘ Espaço), Atalhos e Siri — Figma 05.
// Ficam no alvo do app (é onde o Xcode extrai os metadados das App Intents, como na Fase 0);
// a lógica de copiar, bloqueio e proteção do grupo vive no pacote (IntentSupport).

struct AccountEntity: AppEntity, IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Conta MFA"
    static let defaultQuery = AccountQuery()

    let id: UUID
    let title: String
    let subtitle: String
    let group: String

    init(_ account: SpotlightAccount) {
        id = account.id
        title = account.title
        subtitle = account.subtitle
        group = account.group
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(group.isEmpty ? subtitle : group)")
    }

    /// No índice: só serviço, conta e grupo (nunca segredos, e-mail ou senha).
    var attributeSet: CSSearchableItemAttributeSet {
        let set = CSSearchableItemAttributeSet()
        set.displayName = title
        set.title = title
        set.contentDescription = [group, subtitle].filter { !$0.isEmpty }.joined(separator: " · ")
        set.keywords = [title, subtitle, group, "MFA", "2FA", "código"].filter { !$0.isEmpty }
        return set
    }
}

struct AccountQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [AccountEntity] {
        await MainActor.run {
            IntentSupport.spotlightAccounts().filter { identifiers.contains($0.id) }.map(AccountEntity.init)
        }
    }

    func entities(matching string: String) async throws -> [AccountEntity] {
        await MainActor.run { IntentSupport.search(string).map(AccountEntity.init) }
    }

    func suggestedEntities() async throws -> [AccountEntity] {
        await MainActor.run { IntentSupport.spotlightAccounts().map(AccountEntity.init) }
    }
}

/// Erro com a frase que o sistema mostra.
struct KeyportIntentError: Error, CustomLocalizedStringResourceConvertible {
    let message: String
    var localizedStringResource: LocalizedStringResource { "\(message)" }
}

@MainActor
private func run(_ field: CopyField, _ account: AccountEntity) async throws -> some IntentResult & ProvidesDialog {
    do {
        let message = try await IntentSupport.copy(field, accountID: account.id)
        return .result(dialog: "\(message)")
    } catch let failure as IntentFailure {
        throw KeyportIntentError(message: failure.description)
    }
}

struct CopyCodeIntent: AppIntent {
    static let title: LocalizedStringResource = "Copiar código"
    static let description = IntentDescription("Copia o código MFA atual de uma conta do Keyport. Grupos protegidos pedem Touch ID.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Conta") var account: AccountEntity

    static var parameterSummary: some ParameterSummary { Summary("Copiar código de \(\.$account)") }

    init() {}
    init(account: AccountEntity) { self.account = account }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog { try await run(.code, account) }
}

struct CopyEmailIntent: AppIntent {
    static let title: LocalizedStringResource = "Copiar e-mail"
    static let description = IntentDescription("Copia o e-mail ou usuário guardado na conta.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Conta") var account: AccountEntity

    static var parameterSummary: some ParameterSummary { Summary("Copiar e-mail de \(\.$account)") }

    init() {}

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog { try await run(.email, account) }
}

struct CopyPasswordIntent: AppIntent {
    static let title: LocalizedStringResource = "Copiar senha"
    static let description = IntentDescription("Copia a senha guardada na conta (sempre pede Touch ID).")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Conta") var account: AccountEntity

    static var parameterSummary: some ParameterSummary { Summary("Copiar senha de \(\.$account)") }

    init() {}

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog { try await run(.password, account) }
}

struct OpenAccountIntent: AppIntent {
    static let title: LocalizedStringResource = "Abrir no Keyport"
    static let description = IntentDescription("Abre o Keyport com a conta selecionada.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Conta") var account: AccountEntity

    static var parameterSummary: some ParameterSummary { Summary("Abrir \(\.$account) no Keyport") }

    init() {}

    @MainActor func perform() async throws -> some IntentResult {
        IntentSupport.open(accountID: account.id)
        return .result()
    }
}

struct KeyportShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CopyCodeIntent(),
                    phrases: ["Copiar código no \(.applicationName)", "Copiar código de \(\.$account) no \(.applicationName)"],
                    shortTitle: "Copiar código", systemImageName: "key.fill")
        AppShortcut(intent: CopyEmailIntent(),
                    phrases: ["Copiar e-mail no \(.applicationName)", "Copiar e-mail de \(\.$account) no \(.applicationName)"],
                    shortTitle: "Copiar e-mail", systemImageName: "envelope")
        AppShortcut(intent: CopyPasswordIntent(),
                    phrases: ["Copiar senha no \(.applicationName)", "Copiar senha de \(\.$account) no \(.applicationName)"],
                    shortTitle: "Copiar senha", systemImageName: "lock")
        AppShortcut(intent: OpenAccountIntent(),
                    phrases: ["Abrir \(\.$account) no \(.applicationName)"],
                    shortTitle: "Abrir conta", systemImageName: "macwindow")
    }
}

/// Mantém o índice do Spotlight igual às contas visíveis (apaga tudo e indexa de novo; são poucas).
enum SpotlightIndex {
    @MainActor
    static func reindex() async {
        let entities = IntentSupport.spotlightAccounts().map(AccountEntity.init)
        let index = CSSearchableIndex.default()
        try? await index.deleteAppEntities(ofType: AccountEntity.self)
        if !entities.isEmpty { try? await index.indexAppEntities(entities) }
        KeyportShortcuts.updateAppShortcutParameters()
    }

    @MainActor
    static func install() {
        AppServices.shared.spotlightReindex = { await reindex() }
        AppServices.shared.scheduleSpotlightReindex(after: .milliseconds(500))
    }
}
