import AppKit
import DesignSystem
import SwiftUI
import Vault

/// Ajustes guardados no UserDefaults (tela de Ajustes → Geral).
public enum AppSettings {
    public static let showDockIcon = "general.showDockIcon"
    public static let showMenuBarIcon = "general.showMenuBarIcon"
    public static let launcherHotKey = "general.launcherHotKey"
    public static let clipboardSeconds = "general.clipboardSeconds"
    public static let copyNextNearExpiry = "general.copyNextNearExpiry"
    static let launcherKeyCode = "shortcuts.launcherKeyCode"
    static let launcherModifiers = "shortcuts.launcherModifiers"
    static let launcherKeyLabel = "shortcuts.launcherKeyLabel"

    /// Texto do atalho do launcher (ex.: ⌘⇧2).
    static var launcherShortcut: String {
        GlobalHotKeys.Combo.launcher.display(key: UserDefaults.standard.string(forKey: launcherKeyLabel) ?? "2")
    }

    static func flag(_ key: String) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
    static var clipboardClearAfter: Int { UserDefaults.standard.object(forKey: clipboardSeconds) as? Int ?? 30 }
}

/// O que copiar de uma conta (launcher: ↩ código, ⌥↩ e-mail, ⇧↩ senha).
public enum CopyField: Sendable {
    case code, email, password
}

/// Ação do launcher: copiar um campo, iniciar a sequência (⌘↩) ou digitar o código (⌃↩).
public enum LauncherAction: Sendable, Equatable {
    case copy(CopyField)
    case sequence
    case type
}

extension AppServices {
    /// Abre (ou traz para a frente) a janela principal, mesmo sem nenhuma janela aberta.
    public func showMainWindow() {
        NSApp.activate()
        windowOpener?()
    }

    /// Copia a partir do launcher/barra de menu: o painel já fechou e o foco voltou ao app anterior.
    public func launcherCopy(_ field: CopyField, _ record: AccountRecord) {
        switch field {
        case .code:
            copyCode(record)
        case .email:
            guard !record.email.isEmpty else {
                show(message: "\(record.title) não tem e-mail guardado", systemImage: "envelope")
                return
            }
            library.markUsed(record)
            copyEmail(record)
        case .password:
            guard record.hasPassword else {
                show(message: "\(record.title) não tem senha guardada", systemImage: "key")
                return
            }
            library.markUsed(record)
            Task { await copyPassword(record) }
        }
    }

    /// Executa a ação escolhida no launcher (o painel já fechou e o foco voltou ao outro app).
    public func launcherRun(_ action: LauncherAction, _ record: AccountRecord) {
        switch action {
        case .copy(let field): launcherCopy(field, record)
        case .sequence: Task { await sequence.start(record) }
        case .type: Task { await typeCode(record) }
        }
    }

    /// “Digitar código” (Figma 01, rodapé do painel): digita no campo em foco, para sites que bloqueiam colar.
    public func typeCode(_ record: AccountRecord) async {
        guard Accessibility.isTrusted else {
            Accessibility.requestIfNeeded()
            show(message: "Permita o Keyport em Acessibilidade para digitar o código", detail: "Ajustes → Segurança", systemImage: "keyboard")
            return
        }
        if needsAuthorization(record) {
            guard await authorize(record, reason: "digitar o código de \(record.title)") else { return }
        }
        guard let (code, _) = try? library.codeToCopy(for: record, nextThreshold: AppSettings.flag(AppSettings.copyNextNearExpiry) ? 5 : 0) else { return }
        // Vindo da janela do Keyport: esconde o app para o foco voltar ao campo do outro app.
        if NSApp.isActive {
            NSApp.hide(nil)
            try? await Task.sleep(for: .milliseconds(350))
        }
        await Keystrokes.type(code)
    }

    /// ⌘⇧2 conforme os Ajustes. Avisa se outro app já usa a combinação.
    public func applyHotKeys() {
        let keys = GlobalHotKeys.shared
        if AppSettings.flag(AppSettings.launcherHotKey) {
            let ok = keys.register(1, .launcher) { [weak self] in
                guard let self else { return }
                LauncherPanelController.shared.toggle(services: self)
            }
            hotKeyConflict = !ok
        } else {
            keys.unregister(1)
            hotKeyConflict = false
        }
    }

    /// Sem ícone no Dock o app vive só na barra de menu (Figma 09, Geral).
    public func applyDockPolicy() {
        let regular = AppSettings.flag(AppSettings.showDockIcon) || !AppSettings.flag(AppSettings.showMenuBarIcon)
        NSApp.setActivationPolicy(regular ? .regular : .accessory)
        if regular { NSApp.activate() }
    }
}

/// Toast flutuante para cópias feitas fora da janela (launcher, barra de menu): aparece por cima de qualquer app.
@MainActor
final class FloatingToast {
    static let shared = FloatingToast()
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show(_ toast: AppServices.Toast) {
        let p = panel ?? make()
        panel = p
        let content = ToastView(systemImage: toast.systemImage, message: toast.message, detail: toast.detail).padding(24)
        // Mede fora da janela e fixa o tamanho antes de pôr o conteúdo. Com o sizingOptions padrão o
        // NSHostingView prendia o mín./máx. do painel ao conteúdo; logo depois do Touch ID isso entrava
        // em loop de constraints e o macOS derrubava o app (“Update Constraints in Window”).
        let size = NSHostingController(rootView: content).sizeThatFits(in: NSSize(width: 640, height: 400))
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        let f = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        p.setFrame(NSRect(x: f.midX - size.width / 2, y: f.minY + 56, width: size.width, height: size.height), display: false)
        let host = NSHostingView(rootView: content)
        host.sizingOptions = []
        p.contentView = host
        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.18; p.animator().alphaValue = 1 }
        hideTask?.cancel()
        hideTask = Task { [weak p] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled, let p else { return }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; p.animator().alphaValue = 0 }, completionHandler: { MainActor.assumeIsolated { p.orderOut(nil) } })
        }
    }

    private func make() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        p.sharingType = .none
        return p
    }
}
