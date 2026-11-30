import AppKit
import DesignSystem
import ScreenCaptureKit
import SwiftUI
import Vault

/// Ajustes (⌘,) — Figma 09: Geral, Segurança, Atalhos e Backup.
struct SettingsView: View {
    @AppStorage(AppSettings.settingsTab) private var tab = "general"

    var body: some View {
        TabView(selection: $tab) {
            GeneralSettings().tabItem { Label("Geral", systemImage: "gearshape") }.tag("general")
            SecuritySettings().tabItem { Label("Segurança", systemImage: "lock") }.tag("security")
            ShortcutSettings().tabItem { Label("Atalhos", systemImage: "keyboard") }.tag("shortcuts")
            BackupSettings().tabItem { Label("Backup", systemImage: "archivebox") }.tag("backup")
        }
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct GeneralSettings: View {
    @Environment(AppServices.self) private var services
    @AppStorage(AppSettings.showDockIcon) private var showDock = true
    @AppStorage(AppSettings.showMenuBarIcon) private var showMenuBar = true
    @AppStorage(AppSettings.clipboardSeconds) private var clipboardSeconds = 30
    @AppStorage(AppSettings.copyNextNearExpiry) private var copyNext = true
    @AppStorage(AppSettings.offerClipboardQR) private var offerClipboard = true

    var body: some View {
        Form {
            Section {
                Toggle("Mostrar ícone na barra de menu", isOn: $showMenuBar)
                Toggle("Mostrar ícone no Dock", isOn: $showDock).disabled(!showMenuBar)
                Text(showMenuBar ? "Sem ícone no Dock o Keyport vive só na barra de menu." : "Sem o ícone da barra de menu, o ícone do Dock fica sempre ligado.")
                    .font(.footnote).foregroundStyle(DS.Label.secondary)
            }
            Section {
                Picker("Limpar área de transferência", selection: $clipboardSeconds) {
                    Text("após 15 s").tag(15); Text("após 30 s").tag(30); Text("após 60 s").tag(60); Text("nunca").tag(0)
                }
                Toggle("Nos últimos 5 s, copiar o próximo código", isOn: $copyNext)
                Text("Só limpa se o conteúdo ainda for o que o Keyport copiou.").font(.footnote).foregroundStyle(DS.Label.secondary)
            }
            Section {
                Toggle("Oferecer QR/otpauth copiado", isOn: $offerClipboard)
                Text("Ao abrir ou ativar o Keyport, se houver um link otpauth:// ou imagem de QR copiada, aparece “Adicionar conta copiada?”. Só lê nesse momento; nada em segundo plano.")
                    .font(.footnote).foregroundStyle(DS.Label.secondary)
            }
            Section {
                LabeledContent("Saúde do cofre") {
                    Button("Voltar a avisar contas sem códigos") {
                        let n = services.library.resetNoRecoveryCodes()
                        services.show(message: n == 0 ? "Nenhuma conta marcada “Não tem”" : "\(n) conta(s) voltaram ao alerta", systemImage: "lifepreserver")
                    }
                }
                Text("Desfaz o “Não tem” do alerta de códigos de recuperação.").font(.footnote).foregroundStyle(DS.Label.secondary)
            }
            Section {
                LabeledContent("Ícones dos serviços", value: "Cores de marca embutidas")
                Text("Nada é buscado na internet.").font(.footnote).foregroundStyle(DS.Label.secondary)
            }
        }
        .formStyle(.grouped)
        .onChange(of: showDock) { services.applyDockPolicy() }
        .onChange(of: showMenuBar) { services.applyDockPolicy() }
    }
}

private struct SecuritySettings: View {
    @Environment(AppServices.self) private var services
    @AppStorage(AppSettings.lockOnLaunch) private var lockOnLaunch = true
    @AppStorage(AppSettings.lockAfterMinutes) private var lockAfter = 5
    @AppStorage(AppSettings.lockWithScreen) private var lockWithScreen = true
    @AppStorage(AppSettings.hideFromCapture) private var hideFromCapture = true
    @State private var screenAccess = CGPreflightScreenCaptureAccess()
    @State private var axTrusted = Accessibility.isTrusted
    @State private var error: String?

    var body: some View {
        Form {
            Section("Bloquear o app") {
                Toggle("Ao abrir o Keyport", isOn: guarded($lockOnLaunch))
                Picker("Depois de", selection: guarded($lockAfter)) {
                    Text("1 min sem uso").tag(1); Text("5 min sem uso").tag(5); Text("15 min sem uso").tag(15)
                    Text("1 h sem uso").tag(60); Text("Nunca").tag(0)
                }
                Toggle("Quando a tela do Mac bloquear", isOn: guarded($lockWithScreen))
                LabeledContent("Desbloqueio", value: "Touch ID ou senha do Mac")
                Button("Bloquear agora (⌃⌘L)") { services.lock(); services.lockedAt = .now }
            }
            Section("Privacidade") {
                Toggle("Esconder janelas de gravações e chamadas", isOn: guarded($hideFromCapture))
                Text("Senhas e códigos de recuperação sempre pedem Touch ID, em qualquer grupo. A proteção dos códigos é por grupo (editar grupo).")
                    .font(.footnote).foregroundStyle(DS.Label.secondary)
            }
            Section("Permissões") {
                LabeledContent("Acessibilidade") {
                    HStack {
                        Label(axTrusted ? "Permitida" : "Não permitida", systemImage: axTrusted ? "checkmark" : "exclamationmark.triangle")
                            .foregroundStyle(axTrusted ? DS.Timer.ok : DS.Timer.warn)
                        Button(axTrusted ? "Abrir Ajustes…" : "Permitir…") {
                            if axTrusted { Accessibility.openSettings() } else { axTrusted = Accessibility.requestIfNeeded() }
                        }
                    }
                }
                Text("Necessária para “Digitar código” e para o ⌃⌘V da sequência colar sozinho.").font(.footnote).foregroundStyle(DS.Label.secondary)
                LabeledContent("Gravação de Tela") {
                    HStack {
                        Label(screenAccess ? "Permitida" : "Não solicitada", systemImage: screenAccess ? "checkmark" : "exclamationmark.triangle")
                            .foregroundStyle(screenAccess ? DS.Timer.ok : DS.Timer.warn)
                        Button("Abrir Ajustes…") { QRScanner.openScreenRecordingSettings() }
                    }
                }
                Text("Pedida só na primeira vez que você lê um QR na tela.").font(.footnote).foregroundStyle(DS.Label.secondary)
            }
            if let error { Text(error).foregroundStyle(DS.Timer.danger) }
        }
        .formStyle(.grouped)
        .onAppear { screenAccess = CGPreflightScreenCaptureAccess(); axTrusted = Accessibility.isTrusted }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            screenAccess = CGPreflightScreenCaptureAccess(); axTrusted = Accessibility.isTrusted
        }
    }

    /// Mudar qualquer ajuste de segurança exige Touch ID (Figma 09 [3]).
    private func guarded<T: Equatable>(_ binding: Binding<T>) -> Binding<T> {
        Binding(get: { binding.wrappedValue }, set: { newValue in
            guard newValue != binding.wrappedValue else { return }
            Task {
                if await services.authenticator.authenticate(reason: "mudar os ajustes de segurança") {
                    binding.wrappedValue = newValue
                    error = nil
                    if let window = services.mainWindow {
                        window.sharingType = AppSettings.flag(AppSettings.hideFromCapture) ? .none : .readOnly
                    }
                } else {
                    error = "Ajuste não alterado: Touch ID cancelado."
                }
            }
        })
    }
}

private struct ShortcutSettings: View {
    @Environment(AppServices.self) private var services
    @AppStorage(AppSettings.launcherHotKey) private var hotKey = true
    @AppStorage(AppSettings.spotlightEnabled) private var spotlight = true
    @State private var recording = false
    @State private var monitor: Any?
    @State private var label = AppSettings.launcherShortcut

    var body: some View {
        Form {
            Section {
                Toggle("Atalho global para o launcher", isOn: $hotKey)
                LabeledContent("Abrir launcher") {
                    HStack {
                        Button(recording ? "Pressione o atalho…" : label) { recording ? stop() : start() }
                            .frame(minWidth: 140)
                        if !recording && label != "⌘⇧2" {
                            Button("Padrão") { reset() }
                        }
                    }
                }
                .disabled(!hotKey)
                if recording { Text("esc cancela · ⌫ volta ao padrão").font(.footnote).foregroundStyle(DS.Label.secondary) }
                if services.hotKeyConflict {
                    Label("Outro app já usa \(label). Escolha outra combinação.", systemImage: "exclamationmark.triangle").foregroundStyle(DS.Timer.warn)
                }
            }
            Section("Spotlight, Atalhos e Siri") {
                Toggle("Ações do Keyport no ⌘ Espaço, Atalhos e Siri", isOn: $spotlight)
                Text("“Copiar código / e-mail / senha” de uma conta. O índice guarda só serviço, conta e grupo; grupos podem sair individualmente (editar grupo).")
                    .font(.footnote).foregroundStyle(DS.Label.secondary)
            }
            Section("No launcher") {
                LabeledContent("Copiar código", value: "↩")
                LabeledContent("Copiar e-mail", value: "⌥↩")
                LabeledContent("Copiar senha", value: "⇧↩")
                LabeledContent("Sequência e-mail → senha → código", value: "⌘↩ · depois ⌃⌘V")
                LabeledContent("Digitar código", value: "⌃↩")
                LabeledContent("Copiar direto", value: "⌘1 … ⌘9")
            }
            Section("No app") {
                LabeledContent("Adicionar conta", value: "⌘N")
                LabeledContent("Importar", value: "⇧⌘I")
                LabeledContent("Buscar", value: "⌘F")
                LabeledContent("Detalhes", value: "⌥⌘I")
                LabeledContent("Bloquear", value: "⌃⌘L")
            }
        }
        .formStyle(.grouped)
        .onChange(of: hotKey) { services.applyHotKeys() }
        .onChange(of: spotlight) { services.scheduleSpotlightReindex(after: .zero) }
        .onDisappear(perform: stop)
    }

    private func start() {
        recording = true
        GlobalHotKeys.shared.unregister(1) // senão a combinação atual dispara o launcher
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop(); return nil }                 // esc
            if event.keyCode == 51 { reset(); stop(); return nil }        // ⌫
            guard let combo = GlobalHotKeys.Combo.from(event) else { return nil }
            let key = (event.charactersIgnoringModifiers ?? "").uppercased()
            UserDefaults.standard.set(Int(combo.keyCode), forKey: AppSettings.launcherKeyCode)
            UserDefaults.standard.set(Int(combo.modifiers), forKey: AppSettings.launcherModifiers)
            UserDefaults.standard.set(key == " " ? "Espaço" : key, forKey: AppSettings.launcherKeyLabel)
            stop()
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
        label = AppSettings.launcherShortcut
        services.applyHotKeys()
    }

    private func reset() {
        for key in [AppSettings.launcherKeyCode, AppSettings.launcherModifiers, AppSettings.launcherKeyLabel] {
            UserDefaults.standard.removeObject(forKey: key)
        }
        label = AppSettings.launcherShortcut
        services.applyHotKeys()
    }
}

private struct BackupSettings: View {
    @Environment(AppServices.self) private var services
    @AppStorage(AppSettings.backupAuto) private var auto = false
    @AppStorage(AppSettings.backupFolder) private var folder = ""
    @AppStorage(AppSettings.backupFrequency) private var frequency = "daily"
    @AppStorage(AppSettings.backupKeep) private var keep = 10
    @State private var sheet: Sheet?

    enum Sheet: Identifiable {
        case password, export, restore(URL)
        var id: String {
            switch self {
            case .password: "password"
            case .export: "export"
            case .restore(let url): url.path
            }
        }
    }

    var body: some View {
        let backup = services.backup
        Form {
            Section("Backup automático") {
                Toggle("Ativado", isOn: $auto)
                LabeledContent("Pasta") {
                    HStack {
                        Text(folder.isEmpty ? "Nenhuma" : (folder as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1).truncationMode(.middle).foregroundStyle(folder.isEmpty ? DS.Label.tertiary : DS.Label.primary)
                        Button("Escolher…", action: chooseFolder)
                    }
                }
                Text("Qualquer pasta serve (por exemplo, no iCloud Drive): o arquivo já vai cifrado.").font(.footnote).foregroundStyle(DS.Label.secondary)
                Picker("Frequência", selection: $frequency) {
                    Text("Diário").tag("daily"); Text("Semanal").tag("weekly"); Text("Ao alterar").tag("onChange")
                }
                .pickerStyle(.segmented)
                Picker("Manter", selection: $keep) {
                    Text("Últimos 5").tag(5); Text("Últimos 10").tag(10); Text("Últimos 30").tag(30)
                }
                LabeledContent("Senha do backup") {
                    HStack {
                        Text(backup.hasAutoPassword ? "Definida" : "Não definida").foregroundStyle(backup.hasAutoPassword ? DS.Label.primary : DS.Timer.warn)
                        Button(backup.hasAutoPassword ? "Alterar…" : "Definir…") { sheet = .password }
                    }
                }
                LabeledContent("Último backup") {
                    HStack {
                        if let last = backup.lastBackup {
                            Label("\(last.formatted(date: .abbreviated, time: .shortened)) · \(backup.lastCount) contas", systemImage: "checkmark")
                                .foregroundStyle(DS.Timer.ok)
                        } else {
                            Text("Nunca").foregroundStyle(DS.Label.tertiary)
                        }
                        Button("Fazer agora") { Task { await backup.runNow() } }
                            .disabled(folder.isEmpty || !backup.hasAutoPassword || backup.running)
                    }
                }
                if let error = backup.lastError { Text(error).font(.footnote).foregroundStyle(DS.Timer.danger) }
            }
            Section("Manual") {
                HStack {
                    Button("Exportar agora…") { sheet = .export }
                    Button("Restaurar backup…", action: chooseRestore)
                }
                Text("Exportar pede Touch ID. Restaurar pula contas que já existem.").font(.footnote).foregroundStyle(DS.Label.secondary)
            }
        }
        .formStyle(.grouped)
        .onChange(of: auto) { backup.runIfDue() }
        .onChange(of: frequency) { backup.runIfDue() }
        .sheet(item: $sheet) { item in
            switch item {
            case .password: BackupPasswordSheet(mode: .autoPassword)
            case .export: BackupPasswordSheet(mode: .export(group: nil))
            case .restore(let url): BackupPasswordSheet(mode: .restore(url))
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Usar esta pasta"
        if panel.runModal() == .OK, let url = panel.url { folder = url.path }
    }

    private func chooseRestore() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.keyportBackup]
        panel.prompt = "Restaurar"
        if panel.runModal() == .OK, let url = panel.url { sheet = .restore(url) }
    }
}
