import AppKit
import DesignSystem
import SwiftData
import SwiftUI
import Vault

/// Painel flutuante do ⌘⇧2 (Figma 02). Aparece por cima de qualquer app sem ativar o Keyport,
/// então o foco volta ao app anterior e o código pode ser colado na hora. Some ao perder o foco ou com esc.
@MainActor
final class LauncherPanelController {
    static let shared = LauncherPanelController()
    private var panel: LauncherPanel?

    var isVisible: Bool { panel?.isVisible == true }

    func toggle(services: AppServices) {
        if isVisible { close(); return }
        let p = panel ?? makePanel()
        panel = p
        let host = NSHostingView(rootView: LauncherView(onClose: { [weak self] in self?.close() })
            .environment(services)
            .modelContainer(services.container))
        host.sizingOptions = []
        p.contentView = host
        p.setContentSize(NSSize(width: LauncherView.width, height: LauncherView.height))
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let f = screen?.visibleFrame {
            p.setFrameTopLeftPoint(NSPoint(x: f.midX - p.frame.width / 2, y: f.maxY - f.height * 0.18))
        }
        p.alphaValue = 0
        p.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.14; p.animator().alphaValue = 1 }
    }

    func close() {
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.1; panel.animator().alphaValue = 0 }, completionHandler: { MainActor.assumeIsolated { panel.orderOut(nil) } })
    }

    private func makePanel() -> LauncherPanel {
        let p = LauncherPanel(contentRect: NSRect(x: 0, y: 0, width: LauncherView.width, height: LauncherView.height),
                              styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView], backing: .buffered, defer: true)
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.isMovableByWindowBackground = true
        p.level = .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        // Não aparece em gravações nem em compartilhamento de tela (Figma 02 [8]).
        p.sharingType = .none
        for b in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] { p.standardWindowButton(b)?.isHidden = true }
        p.onResignKey = { [weak self] in self?.close() }
        return p
    }
}

final class LauncherPanel: NSPanel {
    var onResignKey: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func resignKey() {
        super.resignKey()
        onResignKey?()
    }
    override func cancelOperation(_ sender: Any?) { onResignKey?() }
}

/// Busca + lista de contas com código ao vivo. Usado no painel do ⌘⇧2 e na barra de menu.
struct LauncherView: View {
    static let width: CGFloat = 440
    static let height: CGFloat = 420

    let onClose: () -> Void
    var embedded = false
    @Environment(AppServices.self) private var services
    @Query private var accounts: [AccountRecord]
    @State private var query = ""
    @State private var selected = 0
    @FocusState private var focused: Bool

    var body: some View {
        let sections = LauncherSearch.sections(query, records: accounts)
        let rows = LauncherSearch.flattened(sections)
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.title3).foregroundStyle(DS.Label.secondary)
                TextField("Buscar conta", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($focused)
                    .onSubmit { activate(rows, action: actionFromModifiers()) }
                if !embedded { KeyCap("esc") }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            Divider()
            if services.isLocked {
                lockedBody
            } else {
            ScrollViewReader { proxy in
                ScrollView {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        VStack(alignment: .leading, spacing: 0) {
                            content(sections, rows: rows, date: context.date)
                        }
                        .padding(6)
                    }
                }
                .onChange(of: selected) { _, i in proxy.scrollTo(i) }
            }
            }
            Divider()
            HStack(spacing: 14) {
                hint("↩", "Código"); hint("⌥↩", "E-mail"); hint("⇧↩", "Senha"); hint("⌘↩", "Sequência"); hint("⌃↩", "Digitar")
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(DS.Fill.secondary)
        }
        .frame(width: Self.width, height: embedded ? 380 : Self.height)
        .background(.regularMaterial)
        .background(shortcuts(rows))
        .onAppear { focused = true; selected = 0 }
        .onChange(of: query) { selected = 0 }
        .onKeyPress(.downArrow) { selected = min(selected + 1, max(rows.count - 1, 0)); return .handled }
        .onKeyPress(.upArrow) { selected = max(selected - 1, 0); return .handled }
    }

    /// Launcher bloqueado (Figma 10b): a busca continua aceitando texto; resultados depois do Touch ID.
    private var lockedBody: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "touchid").font(.system(size: 36)).foregroundStyle(DS.Timer.danger)
            Text("Toque no Touch ID para ver os resultados").font(.body.weight(.semibold))
            Text("A busca digitada é mantida depois de desbloquear.").font(.callout).foregroundStyle(DS.Label.secondary)
            Button("Desbloquear") { Task { await services.unlock(); focused = true } }
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .task { await services.unlock(); focused = true }
    }

    @ViewBuilder
    private func content(_ sections: [LauncherSearch.Section], rows: [AccountRecord], date: Date) -> some View {
        if rows.isEmpty {
            VStack(spacing: 10) {
                Text(accounts.isEmpty ? "Nenhuma conta ainda." : "Nada encontrado para “\(query)”.")
                    .foregroundStyle(DS.Label.secondary)
                if accounts.isEmpty {
                    Button("Adicionar conta…") {
                        onClose()
                        services.showMainWindow()
                        services.pendingAddAccount = true
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(28)
        }
        ForEach(sections) { section in
            Text(section.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(DS.Label.tertiary)
                .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 4)
            ForEach(section.records) { record in
                let index = rows.firstIndex { $0.id == record.id } ?? 0
                LauncherRow(record: record, display: services.display(for: record, at: date),
                            highlighted: index == selected, shortcut: index < 9 ? index + 1 : nil)
                    .id(index)
                    .onTapGesture { selected = index; activate(rows, action: .copy(.code)) }
            }
        }
    }

    /// ⌘1–9: botões invisíveis com atalho (funcionam com o campo de busca focado).
    private func shortcuts(_ rows: [AccountRecord]) -> some View {
        ZStack {
            ForEach(1...9, id: \.self) { n in
                Button("") {
                    guard rows.indices.contains(n - 1) else { return }
                    selected = n - 1
                    activate(rows, action: .copy(.code))
                }
                .keyboardShortcut(KeyEquivalent(Character(String(n))), modifiers: .command)
            }
        }
        .opacity(0)
        .allowsHitTesting(false)
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 5) {
            KeyCap(key)
            Text(label).font(.subheadline).foregroundStyle(DS.Label.secondary)
        }
    }

    private func actionFromModifiers() -> LauncherAction {
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) { return .sequence }
        if flags.contains(.control) { return .type }
        if flags.contains(.option) { return .copy(.email) }
        if flags.contains(.shift) { return .copy(.password) }
        return .copy(.code)
    }

    private func activate(_ rows: [AccountRecord], action: LauncherAction) {
        guard rows.indices.contains(selected) else { return }
        let record = rows[selected]
        onClose()
        // Copia depois de fechar: o foco já voltou ao app onde o código vai ser colado.
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            services.launcherRun(action, record)
        }
    }
}

/// Linha do launcher (Figma 07, componente Launcher Row).
struct LauncherRow: View {
    let record: AccountRecord
    let display: CodeDisplay?
    let highlighted: Bool
    let shortcut: Int?

    private var color: Color { IssuerCatalog.color(for: record.issuer) ?? GroupColor.named(record.group?.colorName ?? "gray").color }
    private var detail: String {
        [record.group?.name, record.email.isEmpty ? record.subtitle : record.email].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 10) {
            ServiceIcon(title: record.title, color: color, size: 20)
            VStack(alignment: .leading, spacing: 0) {
                Text(record.title).lineLimit(1)
                Text(detail).font(.footnote).lineLimit(1)
                    .foregroundStyle(highlighted ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(DS.Label.secondary))
            }
            Spacer(minLength: 8)
            if display?.locked == true {
                Text("••• •••").font(DS.Font.codeCompact).foregroundStyle(highlighted ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(DS.Label.tertiary))
                Image(systemName: "touchid").font(.caption).foregroundStyle(highlighted ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(DS.Label.tertiary))
            } else if let code = display?.code {
                Text(CodeFormat.grouped(code))
                    .font(DS.Font.codeCompact)
                    .blur(radius: record.group?.blurCodesUntilHover == true && !highlighted ? 5 : 0)
                    .foregroundStyle(highlighted ? AnyShapeStyle(.white) : display?.isExpiring == true ? AnyShapeStyle(DS.Timer.danger) : AnyShapeStyle(DS.code))
                if let remaining = display?.remaining, let period = display?.period {
                    TimerRing(remaining: remaining, period: period, lineWidth: 2.5).frame(width: 16, height: 16)
                }
            } else if display?.hotpCounter != nil {
                Text("HOTP").font(.footnote).foregroundStyle(highlighted ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(DS.Label.tertiary))
            }
            if let shortcut, !highlighted {
                Text("⌘\(shortcut)").font(.caption).foregroundStyle(DS.Label.tertiary).frame(width: 22, alignment: .trailing)
            } else if highlighted {
                Text("↩").font(.caption).foregroundStyle(.white.opacity(0.8)).frame(width: 22, alignment: .trailing)
            }
        }
        .foregroundStyle(highlighted ? AnyShapeStyle(.white) : AnyShapeStyle(DS.Label.primary))
        .padding(.horizontal, 10)
        .frame(height: 40)
        .background(highlighted ? AnyShapeStyle(DS.accent) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: DS.Radius.s))
        .contentShape(Rectangle())
    }
}

/// Tecla desenhada (Figma Key Cap).
struct KeyCap: View {
    let key: String
    init(_ key: String) { self.key = key }
    var body: some View {
        Text(key)
            .font(.caption)
            .foregroundStyle(DS.Label.secondary)
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(DS.Fill.secondary, in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(DS.separator, lineWidth: 0.5))
    }
}

extension SnapshotViews {
    /// Linhas do launcher (a primeira destacada), para conferir com o Figma 02.
    public static func launcherRows(services: AppServices, date: Date) -> some View {
        let records = Array(services.library.accounts().prefix(5))
        return VStack(spacing: 0) {
            ForEach(Array(records.enumerated()), id: \.element.id) { i, record in
                LauncherRow(record: record, display: services.display(for: record, at: date), highlighted: i == 0, shortcut: i + 1)
            }
            HStack(spacing: 14) {
                ForEach([("↩", "Código"), ("⌥↩", "E-mail"), ("⇧↩", "Senha"), ("⌘↩", "Sequência"), ("⌃↩", "Digitar")], id: \.0) { key, label in
                    HStack(spacing: 5) { KeyCap(key); Text(label).font(.subheadline).foregroundStyle(DS.Label.secondary) }
                }
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
        }
        .padding(6)
        .frame(width: LauncherView.width)
        .background(DS.Background.launcher)
    }
}
