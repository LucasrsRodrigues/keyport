import DesignSystem
import SwiftData
import SwiftUI
import Vault

/// Cena principal. O alvo do app (App/) só faz `MainScene()` no @main.
public struct MainScene: Scene {
    let container: ModelContainer
    @State private var services: AppServices
    @AppStorage(AppSettings.showMenuBarIcon) private var showMenuBar = true

    @MainActor
    public init() {
        do {
            let c = try LibraryStore.makeContainer()
            container = c
            let services = AppServices(container: c)
            services.library.ensureDefaultGroups()
            services.startSecurityMonitors()
            services.backup.start()
            _services = State(initialValue: services)
        } catch {
            fatalError("Não foi possível abrir a biblioteca do Keyport: \(error)")
        }
    }

    public var body: some Scene {
        // Janela única: “Abrir Keyport” traz a mesma janela em vez de criar outra.
        Window("Keyport", id: "main") {
            RootView()
                .frame(minWidth: 900, minHeight: 560)
                .environment(services)
        }
        .modelContainer(container)
        .defaultSize(width: 1240, height: 760)
        .windowToolbarStyle(.unified)
        .commands {
            // ⌘N é “Adicionar conta” (botão da toolbar), não “nova janela”.
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appSettings) {
                Button("Bloquear Keyport") { services.lock(); services.lockedAt = .now }
                    .keyboardShortcut("l", modifiers: [.control, .command])
            }
        }

        // Barra de menu (Figma 02). A ligação só grava quando o valor muda: ligada direto ao
        // @AppStorage, a cena se atualizava sem parar (bug de 100% de CPU visto no Shellport).
        MenuBarExtra(isInserted: Binding(get: { showMenuBar }, set: { if $0 != showMenuBar { showMenuBar = $0 } })) {
            MenuBarContent()
                .environment(services)
                .modelContainer(container)
        } label: {
            MenuBarLabel().environment(services)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(services)
                .modelContainer(container)
                .hiddenFromScreenCapture()
                .overlay { if services.isLocked { LockScreenView() } }
        }
    }
}
