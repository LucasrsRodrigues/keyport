import AppIntents
import AppKit
import CoreSpotlight
import OTPKit

/// Contas de demonstração (segredos públicos de exemplo). No app real viriam do cofre.
enum DemoVault {
    struct Item: Sendable {
        let id: String
        let name: String
        let group: String
        let uri: String
    }

    static let items: [Item] = [
        Item(id: "github-empresa", name: "GitHub", group: "Empresa",
             uri: "otpauth://totp/GitHub:lucas@empresa.com?secret=JBSWY3DPEHPK3PXP&issuer=GitHub"),
        Item(id: "aws-empresa", name: "AWS Console", group: "Empresa",
             uri: "otpauth://totp/AWS:root?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ&issuer=AWS"),
        Item(id: "github-pessoal", name: "GitHub", group: "Pessoal",
             uri: "otpauth://totp/GitHub:lucasrs?secret=KRSXG5CTMVRXEZLUKN2XAZLSKNSWG4TFOQ&issuer=GitHub"),
    ]

    static func item(_ id: String) -> Item? { items.first { $0.id == id } }
}

struct AccountEntity: AppEntity, IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Conta MFA"
    static let defaultQuery = AccountQuery()

    let id: String
    let name: String
    let group: String

    init(_ item: DemoVault.Item) {
        id = item.id
        name = item.name
        group = item.group
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(group)")
    }
}

struct AccountQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [AccountEntity] {
        identifiers.compactMap(DemoVault.item).map(AccountEntity.init)
    }

    func entities(matching string: String) async throws -> [AccountEntity] {
        DemoVault.items
            .filter { $0.name.localizedCaseInsensitiveContains(string) || $0.group.localizedCaseInsensitiveContains(string) }
            .map(AccountEntity.init)
    }

    func suggestedEntities() async throws -> [AccountEntity] {
        DemoVault.items.map(AccountEntity.init)
    }
}

enum Pasteboard {
    /// Marca como conteúdo sensível/transitório (gerenciadores de clipboard ignoram).
    @MainActor static func copy(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
        pb.declareTypes([.string, concealed, transient], owner: nil)
        pb.setString(text, forType: .string)
        pb.setString(text, forType: concealed)
        pb.setString("", forType: transient)
    }
}

struct CopyCodeIntent: AppIntent {
    static let title: LocalizedStringResource = "Copiar código"
    static let description = IntentDescription("Copia o código MFA atual de uma conta do Keyport.")
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Conta")
    var account: AccountEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Copiar código de \(\.$account)")
    }

    init() {}
    init(account: AccountEntity) { self.account = account }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let item = DemoVault.item(account.id) else { throw $account.needsValueError() }
        let otp = try OTPAccount(uri: item.uri)
        let code = otp.code()
        Pasteboard.copy(code)
        IntentLog.record("Spotlight/Atalhos copiou \(item.name) (\(item.group))")
        return .result(dialog: "Código de \(account.name) (\(account.group)) copiado")
    }
}

struct KeyportShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CopyCodeIntent(),
            phrases: [
                "Copiar código no \(.applicationName)",
                "Copiar código de \(\.$account) no \(.applicationName)",
            ],
            shortTitle: "Copiar código",
            systemImageName: "key.fill"
        )
    }
}

/// Registro simples para provar que o intent rodou mesmo sem abrir a janela.
enum IntentLog {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/Keyport-IntentLab.log")

    static func record(_ line: String) {
        let text = "\(Date.now.formatted(date: .omitted, time: .standard))  \(line)\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(text.utf8))
            try? handle.close()
        } else {
            try? Data(text.utf8).write(to: url)
        }
    }
}

enum SpotlightIndex {
    /// Indexa as contas como entidades (só nome e grupo — nunca segredo).
    static func reindex() async -> String {
        let entities = DemoVault.items.map(AccountEntity.init)
        do {
            try await CSSearchableIndex.default().indexAppEntities(entities)
            KeyportShortcuts.updateAppShortcutParameters()
            return "Indexadas \(entities.count) contas no Spotlight às \(Date.now.formatted(date: .omitted, time: .standard))"
        } catch {
            return "Falha ao indexar: \(error.localizedDescription)"
        }
    }
}
