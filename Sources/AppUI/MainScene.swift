import DesignSystem
import SwiftData
import SwiftUI
import Vault

/// Cena principal. O alvo do app (App/) só faz `MainScene()` no @main.
public struct MainScene: Scene {
    let container: ModelContainer
    @State private var services: AppServices

    @MainActor
    public init() {
        do {
            let c = try LibraryStore.makeContainer()
            container = c
            let services = AppServices(container: c)
            services.library.ensureDefaultGroups()
            _services = State(initialValue: services)
        } catch {
            fatalError("Não foi possível abrir a biblioteca do Keyport: \(error)")
        }
    }

    public var body: some Scene {
        WindowGroup("Keyport", id: "main") {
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
        }
    }
}
