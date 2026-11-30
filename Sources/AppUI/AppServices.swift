import AppKit
import DesignSystem
import Observation
import OTPKit
import SwiftData
import SwiftUI
import Vault

/// Estado compartilhado do app (biblioteca, toast). Vive no MainActor, como o SwiftUI.
@MainActor
@Observable
public final class AppServices {
    @ObservationIgnored public let container: ModelContainer
    @ObservationIgnored public let library: Library
    /// Segundos até limpar a área de transferência (Ajustes → Geral); 0 = nunca.
    public var clipboardClearAfter: Int { AppSettings.clipboardClearAfter }
    public internal(set) var toast: Toast?
    /// App bloqueado (Figma 10): nada de códigos até o Touch ID.
    public internal(set) var isLocked = false
    public internal(set) var lockedAt: Date?
    /// Grupos “1x por sessão” já liberados nesta sessão.
    public internal(set) var authorizedGroups: Set<UUID> = []
    /// Contas de grupos “a cada cópia” com o código visível até a data.
    public internal(set) var revealedUntil: [UUID: Date] = [:]
    @ObservationIgnored public var authenticator: any Authenticating
    @ObservationIgnored var unlocking = false
    @ObservationIgnored var idleTimer: Timer?
    /// Sequência e-mail → senha → código (⌘↩ no launcher).
    @ObservationIgnored public private(set) lazy var sequence = SequenceController(services: self)
    /// Exportar, restaurar e backup automático.
    @ObservationIgnored public private(set) lazy var backup = BackupManager(services: self)
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    /// Abre a janela principal (registrado pelo rótulo da barra de menu, que vive enquanto o app roda).
    @ObservationIgnored public var windowOpener: (() -> Void)?
    /// A barra de menu pediu “Adicionar conta…”: a janela abre a sheet.
    public var pendingAddAccount = false
    /// O Spotlight pediu “Abrir no Keyport” desta conta: a janela seleciona.
    public var pendingSelection: UUID?
    /// Reindexa o Spotlight (registrado pelo alvo do app, onde vivem as App Intents).
    @ObservationIgnored public var spotlightReindex: (@MainActor () async -> Void)?
    @ObservationIgnored var spotlightTask: Task<Void, Never>?
    @ObservationIgnored var spotlightObserver: NSObjectProtocol?
    /// Janela principal (registrada pela RootView), para saber onde mostrar o toast.
    @ObservationIgnored public weak var mainWindow: NSWindow?
    /// Outro app já usa ⌘⇧2.
    public var hotKeyConflict = false
    /// Conta aberta em “Mostrar QR” (Figma 08).
    public var transferQR: TransferQR?
    /// QR/otpauth copiado encontrado ao ativar o app (Figma 03 [3]).
    public var clipboardOffer: ClipboardOffer?
    @ObservationIgnored var clipboardObserver: NSObjectProtocol?
    @ObservationIgnored var lastClipboardCheck = -1
    @ObservationIgnored var lastHealth: VaultHealth?

    public struct Toast: Equatable, Identifiable {
        public let id = UUID()
        public let message: String
        public let detail: String?
        public let systemImage: String
    }

    public init(container: ModelContainer, vault: any SecretVault = KeychainVault(), authenticator: any Authenticating = SystemAuthenticator()) {
        self.container = container
        self.authenticator = authenticator
        library = Library(context: container.mainContext, vault: vault)
    }

    /// Copia o código da conta (Figma 01 [1]); nos últimos 5 s copia o próximo (01 [3]).
    /// Em grupo protegido (ou com o app bloqueado) pede Touch ID antes.
    public func copyCode(_ record: AccountRecord) {
        guard needsAuthorization(record) else { performCopyCode(record); return }
        Task {
            if await authorize(record, reason: "copiar o código de \(record.title)") { performCopyCode(record) }
        }
    }

    func performCopyCode(_ record: AccountRecord) {
        do {
            let (code, isNext) = try library.codeToCopy(for: record, nextThreshold: AppSettings.flag(AppSettings.copyNextNearExpiry) ? 5 : 0)
            Clipboard.copy(code, clearAfter: clipboardClearAfter)
            show(message: isNext ? "Próximo código do \(record.title) copiado" : "Código do \(record.title) copiado",
                 detail: clearDetail)
        } catch {
            show(message: "Não foi possível ler o segredo de \(record.title)", detail: "\(error)", systemImage: "exclamationmark.triangle")
        }
    }

    public func copyEmail(_ record: AccountRecord) {
        guard !record.email.isEmpty else { return }
        if needsAuthorization(record) {
            Task { if await authorize(record, reason: "copiar o e-mail de \(record.title)") { performCopyEmail(record) } }
        } else {
            performCopyEmail(record)
        }
    }

    func performCopyEmail(_ record: AccountRecord) {
        Clipboard.copy(record.email, clearAfter: clipboardClearAfter)
        show(message: "E-mail do \(record.title) copiado", detail: clearDetail, systemImage: "envelope")
    }

    /// Copia a senha (sempre pede Touch ID — Figma 01 [8]).
    public func copyPassword(_ record: AccountRecord) async {
        // A senha já pede Touch ID no Keychain; com o app bloqueado, desbloqueia antes.
        if isLocked, !(await unlock()) { return }
        do {
            guard let password = try await library.password(for: record) else { return }
            Clipboard.copy(password, clearAfter: clipboardClearAfter)
            show(message: "Senha do \(record.title) copiada", detail: clearDetail, systemImage: "key")
        } catch {
            show(message: "Senha não copiada", detail: "Touch ID cancelado", systemImage: "exclamationmark.triangle")
        }
    }

    /// Código atual, próximo e segundos restantes para desenhar a linha. `nil` se o segredo não puder ser lido.
    public func display(for record: AccountRecord, at date: Date) -> CodeDisplay? {
        guard isCodeVisible(record, at: date) else { return CodeDisplay(locked: true) }
        guard let otp = try? library.otp(for: record) else { return nil }
        if case .hotp(let counter) = otp.kind {
            return CodeDisplay(code: nil, next: nil, remaining: nil, period: nil, hotpCounter: counter)
        }
        return CodeDisplay(code: otp.code(at: date), next: otp.nextCode(at: date),
                           remaining: otp.secondsRemaining(at: date), period: otp.kind.period, hotpCounter: nil)
    }

    private var clearDetail: String? { clipboardClearAfter > 0 ? "limpa em \(clipboardClearAfter)s" : nil }

    public func show(message: String, detail: String? = nil, systemImage: String = "doc.on.clipboard") {
        toastTask?.cancel()
        let new = Toast(message: message, detail: detail, systemImage: systemImage)
        // Sem NSApplication (testes): só guarda o toast.
        guard let app = NSApp as NSApplication? else { toast = new; return }
        // Fora da janela (launcher, barra de menu, outro app na frente): toast flutuante na tela.
        if !app.isActive || mainWindow == nil || app.keyWindow !== mainWindow {
            FloatingToast.shared.show(new)
            return
        }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            toast = new
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { self?.toast = nil }
        }
    }
}

public struct CodeDisplay: Equatable, Sendable {
    public var code: String?
    public var next: String?
    public var remaining: Int?
    public var period: Int?
    public var hotpCounter: UInt64?
    /// Grupo protegido ou app bloqueado: mostra “••• •••” e pede Touch ID ao copiar.
    public var locked = false

    /// Últimos 5 s: mostra o próximo código e o atual fica em vermelho (Figma 01 [3][4]).
    public var isExpiring: Bool { (remaining ?? .max) <= 5 }
}

/// Área de transferência com conteúdo sensível (Figma 02 [6]).
@MainActor
public enum Clipboard {
    static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    /// Última cópia feita pelo próprio Keyport (a oferta de QR copiado ignora).
    static var lastOwnChangeCount = -1

    /// Copia e agenda a limpeza: só limpa se ninguém copiou outra coisa depois (changeCount igual).
    public static func copy(_ text: String, clearAfter seconds: Int, pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.declareTypes([.string, concealed, transient], owner: nil)
        pasteboard.setString(text, forType: .string)
        pasteboard.setString(text, forType: concealed)
        pasteboard.setString("", forType: transient)
        let count = pasteboard.changeCount
        if pasteboard == .general { lastOwnChangeCount = count }
        guard seconds > 0 else { return }
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            clearIfUnchanged(count, pasteboard: pasteboard)
        }
    }

    static func clearIfUnchanged(_ count: Int, pasteboard: NSPasteboard) {
        if pasteboard.changeCount == count { pasteboard.clearContents() }
    }
}
