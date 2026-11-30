import DesignSystem
import SwiftUI

/// Ajustes (⌘,) — Geral (Figma 09). Segurança, Atalhos e Backup chegam na Onda 5.
struct SettingsView: View {
    @Environment(AppServices.self) private var services
    @AppStorage(AppSettings.showDockIcon) private var showDock = true
    @AppStorage(AppSettings.showMenuBarIcon) private var showMenuBar = true
    @AppStorage(AppSettings.launcherHotKey) private var hotKey = true
    @AppStorage(AppSettings.clipboardSeconds) private var clipboardSeconds = 30
    @AppStorage(AppSettings.copyNextNearExpiry) private var copyNext = true

    var body: some View {
        Form {
            Section {
                Toggle("Mostrar ícone na barra de menu", isOn: $showMenuBar)
                Toggle("Mostrar ícone no Dock", isOn: $showDock)
                    .disabled(!showMenuBar)
                Text(showMenuBar ? "Sem ícone no Dock o Keyport vive só na barra de menu." : "Sem o ícone da barra de menu, o ícone do Dock fica sempre ligado.")
                    .font(.footnote).foregroundStyle(DS.Label.secondary)
            }
            Section {
                Toggle("⌘⇧2 abre o launcher de qualquer app", isOn: $hotKey)
                if services.hotKeyConflict {
                    Label("Outro app já usa ⌘⇧2. Desligue o atalho lá ou aqui.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(DS.Timer.warn)
                }
            }
            Section {
                Picker("Limpar área de transferência", selection: $clipboardSeconds) {
                    Text("após 15 s").tag(15); Text("após 30 s").tag(30); Text("após 60 s").tag(60); Text("nunca").tag(0)
                }
                Toggle("Nos últimos 5 s, copiar o próximo código", isOn: $copyNext)
                Text("Só limpa se o conteúdo ainda for o que o Keyport copiou.")
                    .font(.footnote).foregroundStyle(DS.Label.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: showDock) { services.applyDockPolicy() }
        .onChange(of: showMenuBar) { services.applyDockPolicy() }
        .onChange(of: hotKey) { services.applyHotKeys() }
    }
}
