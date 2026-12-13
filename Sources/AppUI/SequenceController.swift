import AppKit
import Carbon.HIToolbox
import DesignSystem
import Observation
import SwiftUI
import Vault

/// Sequência e-mail → senha → código (Figma 02 [5]): copia o primeiro item e, a cada ⌃⌘V, cola o atual
/// no app em foco e prepara o próximo. Esc ou 60 s sem uso encerram e limpam a área de transferência.
@MainActor
@Observable
public final class SequenceController {
    public struct Step: Equatable, Sendable {
        public let field: CopyField
        public let label: String
    }

    /// Passos de uma conta: e-mail e senha só se estiverem guardados; o código sempre.
    public static func plan(email: String, hasPassword: Bool) -> [Step] {
        var steps: [Step] = []
        if !email.isEmpty { steps.append(Step(field: .email, label: "E-mail")) }
        if hasPassword { steps.append(Step(field: .password, label: "Senha")) }
        steps.append(Step(field: .code, label: "Código"))
        return steps
    }

    static let timeout: Duration = .seconds(60)
    private static let pasteHotKey: UInt32 = 2
    private static let escapeHotKey: UInt32 = 3

    @ObservationIgnored private unowned let services: AppServices
    public private(set) var record: AccountRecord?
    public private(set) var steps: [Step] = []
    public private(set) var index = 0
    public var isActive: Bool { record != nil }
    /// Sem Acessibilidade, ⌃⌘V só avança: o usuário cola com ⌘V.
    public private(set) var canPaste = false
    @ObservationIgnored private var password: String?
    @ObservationIgnored private var lastChangeCount = 0
    @ObservationIgnored private var timeoutTask: Task<Void, Never>?
    @ObservationIgnored private let hud = SequenceHUD()

    init(services: AppServices) {
        self.services = services
    }

    public func start(_ record: AccountRecord) async {
        if isActive { finish(message: nil) }
        if services.needsAuthorization(record) {
            guard await services.authorize(record, reason: "iniciar a sequência de \(record.title)") else { return }
        }
        if record.hasPassword {
            guard let value = try? await services.library.password(for: record) else {
                services.show(message: "Sequência cancelada", detail: "Touch ID da senha cancelado", systemImage: "exclamationmark.triangle")
                return
            }
            password = value
        }
        canPaste = Accessibility.isTrusted
        if !canPaste { Accessibility.requestIfNeeded() }
        self.record = record
        steps = Self.plan(email: record.email, hasPassword: record.hasPassword)
        index = 0
        services.library.markUsed(record)
        GlobalHotKeys.shared.register(Self.pasteHotKey, GlobalHotKeys.Combo(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(controlKey | cmdKey))) { [weak self] in
            self?.pasteAndAdvance()
        }
        GlobalHotKeys.shared.register(Self.escapeHotKey, GlobalHotKeys.Combo(keyCode: UInt32(kVK_Escape), modifiers: 0)) { [weak self] in
            self?.finish(message: "Sequência encerrada")
        }
        copyCurrent()
        hud.show(self)
        restartTimeout()
    }

    /// ⌃⌘V: cola o item atual e prepara o próximo.
    func pasteAndAdvance() {
        guard isActive else { return }
        canPaste = Accessibility.isTrusted
        if canPaste { Keystrokes.paste() }
        Task {
            try? await Task.sleep(for: .milliseconds(180))
            advance()
        }
    }

    func advance() {
        guard isActive else { return }
        index += 1
        if index >= steps.count {
            finish(message: "Sequência de \(record?.title ?? "") concluída")
        } else {
            copyCurrent()
            hud.show(self)
            restartTimeout()
        }
    }

    public func finish(message: String?) {
        guard isActive else { return }
        GlobalHotKeys.shared.unregister(Self.pasteHotKey)
        GlobalHotKeys.shared.unregister(Self.escapeHotKey)
        timeoutTask?.cancel()
        Clipboard.clearIfUnchanged(lastChangeCount, pasteboard: .general)
        password = nil
        record = nil
        steps = []
        index = 0
        hud.hide()
        if let message { services.show(message: message, systemImage: "checkmark.circle") }
    }

    private func copyCurrent() {
        guard let record, steps.indices.contains(index) else { return }
        let value: String
        switch steps[index].field {
        case .email: value = record.email
        case .password: value = password ?? ""
        case .code:
            guard let (code, _) = try? services.library.codeToCopy(for: record, nextThreshold: AppSettings.flag(AppSettings.copyNextNearExpiry) ? 5 : 0) else {
                finish(message: "Não foi possível gerar o código")
                return
            }
            value = code
        }
        Clipboard.copy(value, clearAfter: services.clipboardClearAfter)
        lastChangeCount = NSPasteboard.general.changeCount
    }

    private func restartTimeout() {
        timeoutTask?.cancel()
        timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: Self.timeout)
            guard !Task.isCancelled else { return }
            self?.finish(message: "Sequência encerrada por inatividade")
        }
    }
}

/// HUD da sequência (Figma 02, “Sequence HUD”): fica por cima de tudo, sem pegar o foco.
///
/// Feito em AppKit com frames calculados à mão, como o toast flutuante: painéis pequenos só toleram
/// ~2 passes de constraints por ciclo, e um NSHostingView aqui dentro podia entrar no loop
/// “Update Constraints in Window” e derrubar o app. É redesenhado a cada passo da sequência.
@MainActor
final class SequenceHUD {
    private var panel: NSPanel?
    private var iconCache: (title: String, image: NSImage)?

    func show(_ controller: SequenceController) {
        guard let record = controller.record else { hide(); return }
        let wasVisible = panel?.isVisible == true
        let p = panel ?? make()
        panel = p
        let content = makeContent(record: record, steps: controller.steps, index: controller.index, canPaste: controller.canPaste)
        let size = content.frame.size
        if wasVisible {
            // Mantém o centro e a base: só a largura muda entre um passo e outro.
            let old = p.frame
            p.setFrame(NSRect(x: (old.midX - size.width / 2).rounded(), y: old.minY, width: size.width, height: size.height), display: false)
        } else {
            let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
            let f = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            p.setFrame(NSRect(x: (f.midX - size.width / 2).rounded(), y: f.minY + 110, width: size.width, height: size.height), display: false)
        }
        p.contentView = content
        p.orderFrontRegardless()
    }

    func hide() { panel?.orderOut(nil) }

    enum ChipState { case done, now, next }

    func makeContent(record: AccountRecord, steps: [SequenceController.Step], index: Int, canPaste: Bool) -> NSView {
        let margin: CGFloat = 20, padH: CGFloat = 16, padV: CGFloat = 10, rowGap: CGFloat = 6, itemGap: CGFloat = 10

        // Linha 1: ícone, “Sequência” e os passos.
        var row: [NSView] = []
        let icon = NSImageView(image: serviceIcon(for: record))
        icon.frame.size = NSSize(width: 20, height: 20)
        row.append(icon)
        row.append(Self.label("Sequência", .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold), .labelColor))
        for (i, step) in steps.enumerated() {
            if i > 0 { row.append(Self.label("→", .systemFont(ofSize: NSFont.systemFontSize), .tertiaryLabelColor)) }
            row.append(Self.chip(step.label, state: i < index ? .done : i == index ? .now : .next))
        }
        let rowHeight = row.map(\.frame.height).max() ?? 20
        let rowWidth = row.map(\.frame.width).reduce(0, +) + itemGap * CGFloat(row.count - 1)

        // Linha 2: dica.
        let hint = Self.label(canPaste ? "⌃⌘V cola e avança · esc encerra" : "Cole com ⌘V e aperte ⌃⌘V para avançar · esc encerra",
                              .systemFont(ofSize: NSFont.smallSystemFontSize - 1), .secondaryLabelColor)

        let boxSize = NSSize(width: ceil(max(rowWidth, hint.frame.width) + padH * 2),
                             height: ceil(rowHeight + rowGap + hint.frame.height + padV * 2))
        let root = NSView(frame: NSRect(x: 0, y: 0, width: boxSize.width + margin * 2, height: boxSize.height + margin * 2))
        root.wantsLayer = true

        let shadowBox = NSView(frame: NSRect(x: margin, y: margin, width: boxSize.width, height: boxSize.height))
        shadowBox.wantsLayer = true
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
        shadow.shadowBlurRadius = 16
        shadow.shadowOffset = NSSize(width: 0, height: -8)
        shadowBox.shadow = shadow
        root.addSubview(shadowBox)

        let material = NSVisualEffectView(frame: shadowBox.bounds)
        material.material = .popover
        material.blendingMode = .behindWindow
        material.state = .active
        material.wantsLayer = true
        material.layer?.cornerRadius = 22
        material.layer?.cornerCurve = .continuous
        material.layer?.masksToBounds = true
        material.layer?.borderWidth = 0.5
        NSApp?.effectiveAppearance.performAsCurrentDrawingAppearance {
            material.layer?.borderColor = NSColor.separatorColor.cgColor
        }
        shadowBox.addSubview(material)

        // Coordenadas do AppKit: y cresce para cima, então a dica fica embaixo.
        hint.frame.origin = NSPoint(x: ((boxSize.width - hint.frame.width) / 2).rounded(), y: padV)
        material.addSubview(hint)
        let rowY = padV + hint.frame.height + rowGap
        var x = ((boxSize.width - rowWidth) / 2).rounded()
        for item in row {
            item.frame.origin = NSPoint(x: x, y: (rowY + (rowHeight - item.frame.height) / 2).rounded())
            material.addSubview(item)
            x += item.frame.width + itemGap
        }

        root.setAccessibilityElement(true)
        let current = steps.indices.contains(index) ? steps[index].label : ""
        root.setAccessibilityLabel("Sequência de \(record.title), passo atual: \(current)")
        return root
    }

    private static func label(_ text: String, _ font: NSFont, _ color: NSColor) -> NSTextField {
        let l = NSTextField(labelWithString: text)
        l.font = font
        l.textColor = color
        l.lineBreakMode = .byTruncatingTail
        l.maximumNumberOfLines = 1
        l.sizeToFit()
        l.frame.size = NSSize(width: min(ceil(l.frame.width), 520), height: ceil(l.frame.height))
        return l
    }

    private static func chip(_ text: String, state: ChipState) -> NSView {
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize - 1)
        let color: NSColor = switch state {
        case .now: .white
        case .done: .secondaryLabelColor
        case .next: .tertiaryLabelColor
        }
        let title = label(state == .now ? "\(text)  ⌃⌘V" : text, font, color)
        var parts: [NSView] = []
        if state == .done {
            let check = NSImageView()
            let config = NSImage.SymbolConfiguration(pointSize: NSFont.smallSystemFontSize - 2, weight: .bold)
            check.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: "concluído")?.withSymbolConfiguration(config)
            check.contentTintColor = NSColor(DS.Timer.ok)
            check.frame.size = check.image.map { NSSize(width: ceil($0.size.width), height: ceil($0.size.height)) } ?? NSSize(width: 9, height: 9)
            parts.append(check)
        }
        parts.append(title)
        let gap: CGFloat = 4, padH: CGFloat = 8, padV: CGFloat = 3
        let h = (parts.map(\.frame.height).max() ?? 14) + padV * 2
        let w = parts.map(\.frame.width).reduce(0, +) + gap * CGFloat(parts.count - 1) + padH * 2
        let box = NSView(frame: NSRect(x: 0, y: 0, width: ceil(w), height: ceil(h)))
        if state == .now {
            box.wantsLayer = true
            box.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
            box.layer?.cornerRadius = box.frame.height / 2
        }
        var x = padH
        for part in parts {
            part.frame.origin = NSPoint(x: x, y: ((box.frame.height - part.frame.height) / 2).rounded())
            box.addSubview(part)
            x += part.frame.width + gap
        }
        return box
    }

    /// O ícone do serviço é desenhado uma vez numa imagem, fora da janela (sem SwiftUI no painel).
    private func serviceIcon(for record: AccountRecord) -> NSImage {
        if let iconCache, iconCache.title == record.title { return iconCache.image }
        let color = IssuerCatalog.color(for: record.issuer) ?? GroupColor.named(record.group?.colorName ?? "gray").color
        let renderer = ImageRenderer(content: ServiceIcon(title: record.title, color: color, size: 20))
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        let image = renderer.nsImage ?? NSImage(size: NSSize(width: 20, height: 20))
        iconCache = (record.title, image)
        return image
    }

    private func make() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.sharingType = .none
        return p
    }
}
