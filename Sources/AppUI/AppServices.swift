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
    /// Segundos até limpar a área de transferência (Ajustes → Geral na Onda 5).
    public var clipboardClearAfter: Int = 30
    public private(set) var toast: Toast?
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    public struct Toast: Equatable, Identifiable {
        public let id = UUID()
        public let message: String
        public let detail: String?
        public let systemImage: String
    }

    public init(container: ModelContainer, vault: any SecretVault = KeychainVault()) {
        self.container = container
        library = Library(context: container.mainContext, vault: vault)
    }

    /// Copia o código da conta (Figma 01 [1]); nos últimos 5 s copia o próximo (01 [3]).
    public func copyCode(_ record: AccountRecord) {
        do {
            let (code, isNext) = try library.codeToCopy(for: record)
            Clipboard.copy(code, clearAfter: clipboardClearAfter)
            show(message: isNext ? "Próximo código do \(record.title) copiado" : "Código do \(record.title) copiado",
                 detail: "limpa em \(clipboardClearAfter)s")
        } catch {
            show(message: "Não foi possível ler o segredo de \(record.title)", detail: "\(error)", systemImage: "exclamationmark.triangle")
        }
    }

    public func copyEmail(_ record: AccountRecord) {
        guard !record.email.isEmpty else { return }
        Clipboard.copy(record.email, clearAfter: clipboardClearAfter)
        show(message: "E-mail do \(record.title) copiado", detail: "limpa em \(clipboardClearAfter)s", systemImage: "envelope")
    }

    /// Copia a senha (sempre pede Touch ID — Figma 01 [8]).
    public func copyPassword(_ record: AccountRecord) async {
        do {
            guard let password = try await library.password(for: record) else { return }
            Clipboard.copy(password, clearAfter: clipboardClearAfter)
            show(message: "Senha do \(record.title) copiada", detail: "limpa em \(clipboardClearAfter)s", systemImage: "key")
        } catch {
            show(message: "Senha não copiada", detail: "Touch ID cancelado", systemImage: "exclamationmark.triangle")
        }
    }

    /// Código atual, próximo e segundos restantes para desenhar a linha. `nil` se o segredo não puder ser lido.
    public func display(for record: AccountRecord, at date: Date) -> CodeDisplay? {
        guard let otp = try? library.otp(for: record) else { return nil }
        if case .hotp(let counter) = otp.kind {
            return CodeDisplay(code: nil, next: nil, remaining: nil, period: nil, hotpCounter: counter)
        }
        return CodeDisplay(code: otp.code(at: date), next: otp.nextCode(at: date),
                           remaining: otp.secondsRemaining(at: date), period: otp.kind.period, hotpCounter: nil)
    }

    public func show(message: String, detail: String? = nil, systemImage: String = "doc.on.clipboard") {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            toast = Toast(message: message, detail: detail, systemImage: systemImage)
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

    /// Últimos 5 s: mostra o próximo código e o atual fica em vermelho (Figma 01 [3][4]).
    public var isExpiring: Bool { (remaining ?? .max) <= 5 }
}

/// Área de transferência com conteúdo sensível (Figma 02 [6]).
@MainActor
public enum Clipboard {
    static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    /// Copia e agenda a limpeza: só limpa se ninguém copiou outra coisa depois (changeCount igual).
    public static func copy(_ text: String, clearAfter seconds: Int, pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.declareTypes([.string, concealed, transient], owner: nil)
        pasteboard.setString(text, forType: .string)
        pasteboard.setString(text, forType: concealed)
        pasteboard.setString("", forType: transient)
        let count = pasteboard.changeCount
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
