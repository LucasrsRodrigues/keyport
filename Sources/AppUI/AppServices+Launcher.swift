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
        // Toast em AppKit puro, com frames calculados à mão (sem NSHostingView nem Auto Layout).
        // O painel tem tão poucas views que o AppKit só tolera ~2 passes de constraints por ciclo;
        // com SwiftUI dentro, qualquer nova proposta de tamanho no instante em que o Touch ID fecha
        // estourava o limite e o macOS derrubava o app (“Update Constraints in Window”) — mesmo com
        // sizingOptions = [] (v1.0.1). Visual igual ao ToastView do DesignSystem.
        let content = Self.makeContent(toast)
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        let f = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = content.frame.size
        p.setFrame(NSRect(x: (f.midX - size.width / 2).rounded(), y: f.minY + 56, width: size.width, height: size.height), display: false)
        p.contentView = content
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

    /// Cápsula com material, ícone, mensagem e detalhe; margem de 24 pt para a sombra.
    static func makeContent(_ toast: AppServices.Toast) -> NSView {
        let margin: CGFloat = 24, padH: CGFloat = 14, padV: CGFloat = 8, gap = DS.Space.s

        func label(_ text: String, _ font: NSFont, _ color: NSColor) -> NSTextField {
            let l = NSTextField(labelWithString: text)
            l.font = font
            l.textColor = color
            l.lineBreakMode = .byTruncatingTail
            l.maximumNumberOfLines = 1
            l.sizeToFit()
            l.frame.size.width = min(ceil(l.frame.width), 420)
            l.frame.size.height = ceil(l.frame.height)
            return l
        }

        let icon = NSImageView()
        let symbolConfig = NSImage.SymbolConfiguration(pointSize: NSFont.systemFontSize, weight: .regular)
        icon.image = NSImage(systemSymbolName: toast.systemImage, accessibilityDescription: nil)?.withSymbolConfiguration(symbolConfig)
        icon.contentTintColor = .controlAccentColor
        icon.frame.size = icon.image.map { NSSize(width: ceil($0.size.width), height: ceil($0.size.height)) } ?? NSSize(width: 16, height: 16)

        var items: [NSView] = [icon, label(toast.message, .systemFont(ofSize: NSFont.systemFontSize), .labelColor)]
        if let detail = toast.detail {
            items.append(label(detail, .systemFont(ofSize: NSFont.systemFontSize - 1), .tertiaryLabelColor))
        }

        let rowHeight = items.map(\.frame.height).max() ?? 16
        let rowWidth = items.map(\.frame.width).reduce(0, +) + gap * CGFloat(items.count - 1)
        let capsule = NSSize(width: ceil(rowWidth + padH * 2), height: ceil(rowHeight + padV * 2))

        let root = NSView(frame: NSRect(x: 0, y: 0, width: capsule.width + margin * 2, height: capsule.height + margin * 2))
        root.wantsLayer = true

        // Sombra (raio 16, y 8, 20%) num container sem recorte; o material vai recortado dentro dele.
        let shadowBox = NSView(frame: NSRect(x: margin, y: margin, width: capsule.width, height: capsule.height))
        shadowBox.wantsLayer = true
        shadowBox.shadow = {
            let s = NSShadow()
            s.shadowColor = NSColor.black.withAlphaComponent(0.2)
            s.shadowBlurRadius = 16
            s.shadowOffset = NSSize(width: 0, height: -8)
            return s
        }()
        root.addSubview(shadowBox)

        let material = NSVisualEffectView(frame: shadowBox.bounds)
        material.material = .popover
        material.blendingMode = .behindWindow
        material.state = .active
        material.wantsLayer = true
        material.layer?.cornerRadius = capsule.height / 2
        material.layer?.masksToBounds = true
        material.layer?.borderWidth = 0.5
        NSApp?.effectiveAppearance.performAsCurrentDrawingAppearance {
            material.layer?.borderColor = NSColor.separatorColor.cgColor
        }
        shadowBox.addSubview(material)

        var x = padH
        for item in items {
            item.frame.origin = NSPoint(x: x, y: ((capsule.height - item.frame.height) / 2).rounded())
            material.addSubview(item)
            x += item.frame.width + gap
        }
        root.setAccessibilityElement(true)
        root.setAccessibilityLabel([toast.message, toast.detail].compactMap { $0 }.joined(separator: ", "))
        return root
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
