import Foundation
import SwiftData
import Vault

extension AppSettings {
    /// Ações no Spotlight, Atalhos e Siri (Ajustes → Atalhos). Padrão: ligado.
    public static let spotlightEnabled = "shortcuts.spotlightEnabled"
}

/// Erros mostrados pelo Spotlight/Atalhos quando a ação não copia.
public enum IntentFailure: Error, Equatable, CustomStringConvertible {
    case disabled
    case notFound
    case cancelled
    case missing(String)
    case failed(String)

    public var description: String {
        switch self {
        case .disabled: "As ações do Keyport estão desligadas em Ajustes → Atalhos."
        case .notFound: "Conta não encontrada (ou escondida do Spotlight)."
        case .cancelled: "Não copiado: Touch ID cancelado."
        case .missing(let what): "Esta conta não tem \(what) guardado."
        case .failed(let detail): "Não foi possível copiar: \(detail)"
        }
    }
}

/// Uma conta como o Spotlight vê: só serviço, conta e grupo — nunca segredos (Figma 05 [2]).
public struct SpotlightAccount: Sendable, Equatable {
    public let id: UUID
    public let title: String
    public let subtitle: String
    public let group: String
}

/// Ponte entre as App Intents (no alvo do app) e o cofre/proteção (no pacote).
@MainActor
public enum IntentSupport {
    /// Contas que podem aparecer no Spotlight: fora do arquivo, de grupos com “Mostrar no Spotlight”.
    public static func spotlightAccounts(_ services: AppServices = .shared) -> [SpotlightAccount] {
        guard AppSettings.flag(AppSettings.spotlightEnabled) else { return [] }
        return services.library.allAccounts()
            .filter { !$0.archived && ($0.group?.showInSpotlight ?? true) }
            .map { SpotlightAccount(id: $0.id, title: $0.title, subtitle: $0.subtitle, group: $0.group?.name ?? "") }
    }

    public static func search(_ text: String, _ services: AppServices = .shared) -> [SpotlightAccount] {
        let ids = Set(spotlightAccounts(services).map(\.id))
        let records = services.library.allAccounts().filter { ids.contains($0.id) }
        let ranked = text.isEmpty ? records : LauncherSearch.flattened(LauncherSearch.sections(text, records: records))
        return ranked.map { SpotlightAccount(id: $0.id, title: $0.title, subtitle: $0.subtitle, group: $0.group?.name ?? "") }
    }

    /// Copia pela ação do Spotlight/Atalhos. Respeita bloqueio e proteção do grupo (Figma 05 [3]).
    /// Devolve a frase que o sistema mostra.
    public static func copy(_ field: CopyField, accountID: UUID, _ services: AppServices = .shared) async throws -> String {
        guard AppSettings.flag(AppSettings.spotlightEnabled) else { throw IntentFailure.disabled }
        guard spotlightAccounts(services).contains(where: { $0.id == accountID }),
              let record = services.library.allAccounts().first(where: { $0.id == accountID }) else { throw IntentFailure.notFound }
        let label = record.group.map { "\(record.title) (\($0.name))" } ?? record.title

        switch field {
        case .code:
            if services.needsAuthorization(record) {
                guard await services.authorize(record, reason: "copiar o código de \(record.title)") else { throw IntentFailure.cancelled }
            }
            do {
                let (code, isNext) = try services.library.codeToCopy(for: record, nextThreshold: AppSettings.flag(AppSettings.copyNextNearExpiry) ? 5 : 0)
                Clipboard.copy(code, clearAfter: services.clipboardClearAfter)
                return isNext ? "Próximo código de \(label) copiado" : "Código de \(label) copiado"
            } catch {
                throw IntentFailure.failed("\(error)")
            }
        case .email:
            guard !record.email.isEmpty else { throw IntentFailure.missing("e-mail") }
            if services.needsAuthorization(record) {
                guard await services.authorize(record, reason: "copiar o e-mail de \(record.title)") else { throw IntentFailure.cancelled }
            }
            services.library.markUsed(record)
            Clipboard.copy(record.email, clearAfter: services.clipboardClearAfter)
            return "E-mail de \(label) copiado"
        case .password:
            guard record.hasPassword else { throw IntentFailure.missing("senha") }
            if services.isLocked, !(await services.unlock()) { throw IntentFailure.cancelled }
            // A senha pede Touch ID no próprio Keychain.
            guard let password = try? await services.library.password(for: record) else { throw IntentFailure.cancelled }
            services.library.markUsed(record)
            Clipboard.copy(password, clearAfter: services.clipboardClearAfter)
            return "Senha de \(label) copiada"
        }
    }

    /// “Abrir no Keyport”: traz a janela já com a conta selecionada.
    public static func open(accountID: UUID, _ services: AppServices = .shared) {
        services.pendingSelection = accountID
        services.showMainWindow()
    }
}

extension AppServices {
    /// Instância única do app: a janela, a barra de menu e as App Intents usam a mesma.
    public static let shared: AppServices = {
        do {
            let services = AppServices(container: try LibraryStore.makeContainer())
            services.library.ensureDefaultGroups()
            services.startSecurityMonitors()
            services.backup.start()
            services.startSpotlightSync()
            services.startClipboardWatch()
            return services
        } catch {
            fatalError("Não foi possível abrir a biblioteca do Keyport: \(error)")
        }
    }()

    /// Reindexa o Spotlight 2 s depois de qualquer mudança salva (e uma vez ao abrir).
    func startSpotlightSync() {
        spotlightObserver = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleSpotlightReindex() }
        }
    }

    public func scheduleSpotlightReindex(after delay: Duration = .seconds(2)) {
        spotlightTask?.cancel()
        spotlightTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let reindex = self?.spotlightReindex else { return }
            await reindex()
        }
    }
}
