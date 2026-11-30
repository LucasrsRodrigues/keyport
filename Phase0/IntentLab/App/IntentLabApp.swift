import OTPKit
import SwiftUI

@main
struct IntentLabApp: App {
    var body: some Scene {
        WindowGroup("Keyport IntentLab") {
            ContentView()
                .frame(minWidth: 460, minHeight: 320)
        }
    }
}

struct ContentView: View {
    @State private var status = "Indexando…"

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Fase 0 · App Intents no Spotlight").font(.title2.bold())
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(DemoVault.items, id: \.id) { item in
                        if let account = try? OTPAccount(uri: item.uri) {
                            HStack {
                                Text("\(item.name) · \(item.group)")
                                Spacer()
                                Text(account.code(at: context.date)).font(.system(.title3, design: .monospaced))
                                Text("\(account.secondsRemaining(at: context.date) ?? 0)s").foregroundStyle(.secondary).frame(width: 32)
                            }
                        }
                    }
                }
            }
            Divider()
            Text(status).font(.callout).foregroundStyle(.secondary)
            Text("Teste: ⌘ Espaço → “Copiar código” → escolha a conta. Depois cole aqui para comparar.")
                .font(.callout)
            HStack {
                Button("Reindexar Spotlight") { Task { status = await SpotlightIndex.reindex() } }
                Button("Abrir log") { NSWorkspace.shared.open(IntentLog.url) }
            }
        }
        .padding(24)
        .task { status = await SpotlightIndex.reindex() }
    }
}
