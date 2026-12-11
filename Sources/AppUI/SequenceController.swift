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
@MainActor
final class SequenceHUD {
    private var panel: NSPanel?

    func show(_ controller: SequenceController) {
        let p = panel ?? make()
        panel = p
        let host = NSHostingView(rootView: SequenceHUDView(controller: controller).padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity))
        // Tamanho fixo (560×96): o conteúdo muda a cada segundo e não pode redimensionar a janela.
        host.sizingOptions = []
        p.contentView = host
        let size = NSSize(width: 560, height: 96)
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let f = screen?.visibleFrame {
            p.setFrame(NSRect(x: f.midX - size.width / 2, y: f.minY + 110, width: size.width, height: size.height), display: true)
        }
        p.orderFrontRegardless()
    }

    func hide() { panel?.orderOut(nil) }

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

struct SequenceHUDView: View {
    let controller: SequenceController

    var body: some View {
        if let record = controller.record {
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    ServiceIcon(title: record.title, color: IssuerCatalog.color(for: record.issuer) ?? GroupColor.named(record.group?.colorName ?? "gray").color, size: 20)
                    Text("Sequência").font(.body.weight(.semibold))
                    ForEach(Array(controller.steps.enumerated()), id: \.offset) { i, step in
                        if i > 0 { Text("→").foregroundStyle(DS.Label.tertiary) }
                        chip(step.label, state: i < controller.index ? .done : i == controller.index ? .now : .next)
                    }
                }
                Text(controller.canPaste ? "⌃⌘V cola e avança · esc encerra" : "Cole com ⌘V e aperte ⌃⌘V para avançar · esc encerra")
                    .font(.caption).foregroundStyle(DS.Label.secondary)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(DS.separator, lineWidth: 0.5))
            .shadow(color: .black.opacity(0.25), radius: 16, y: 8)
            .frame(maxWidth: .infinity)
            .animation(.easeOut(duration: 0.18), value: controller.index)
        }
    }

    private enum ChipState { case done, now, next }

    private func chip(_ label: String, state: ChipState) -> some View {
        HStack(spacing: 4) {
            if state == .done { Image(systemName: "checkmark").font(.caption2.weight(.bold)).foregroundStyle(DS.Timer.ok) }
            Text(state == .now ? "\(label)  ⌃⌘V" : label)
        }
        .font(.callout)
        .foregroundStyle(state == .now ? AnyShapeStyle(.white) : state == .done ? AnyShapeStyle(DS.Label.secondary) : AnyShapeStyle(DS.Label.tertiary))
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(state == .now ? AnyShapeStyle(DS.accent) : AnyShapeStyle(.clear), in: Capsule())
    }
}
