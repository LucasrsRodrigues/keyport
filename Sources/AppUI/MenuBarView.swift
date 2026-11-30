import AppKit
import DesignSystem
import SwiftData
import SwiftUI
import Vault

/// Ícone da barra de menu (Figma 03 — Brand/Keyport Menu Bar Icon, template).
/// Fica vivo enquanto o app roda: é daqui que o atalho global e o “Abrir Keyport” abrem a janela.
struct MenuBarLabel: View {
    @Environment(AppServices.self) private var services
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        // O rótulo do MenuBarExtra só pode ser Image/Text: um HStack aqui deixava a cena se
        // atualizando sem parar (100% de CPU no Shellport).
        Image(nsImage: KeyportMenuBarIcon.templateImage)
            .onAppear {
                services.windowOpener = { openWindow(id: "main") }
                services.applyHotKeys()
                services.applyDockPolicy()
            }
    }
}

/// Conteúdo da barra de menu: o mesmo launcher do ⌘⇧2 + ações do app.
struct MenuBarContent: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            LauncherView(onClose: { dismiss() }, embedded: true)
            Divider()
            VStack(spacing: 0) {
                item("Abrir Keyport", "⌘0") { services.showMainWindow() }.keyboardShortcut("0")
                item("Adicionar conta…", "⌘N") {
                    services.showMainWindow()
                    services.pendingAddAccount = true
                }
                .keyboardShortcut("n")
                item("Ajustes…", "⌘,") {
                    NSApp.activate()
                    NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                }
                .keyboardShortcut(",")
                item("Sair do Keyport", "⌘Q") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
            .padding(6)
        }
        .frame(width: LauncherView.width)
    }

    private func item(_ title: String, _ shortcut: String, action: @escaping () -> Void) -> some View {
        Button {
            dismiss()
            action()
        } label: {
            HStack {
                Text(title)
                Spacer()
                Text(shortcut).foregroundStyle(DS.Label.tertiary)
            }
            .padding(.horizontal, 10).padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(MenuRowStyle())
    }
}

private struct MenuRowStyle: ButtonStyle {
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(hovering || configuration.isPressed ? AnyShapeStyle(DS.Fill.secondary) : AnyShapeStyle(.clear),
                        in: RoundedRectangle(cornerRadius: DS.Radius.s))
            .onHover { hovering = $0 }
    }
}
