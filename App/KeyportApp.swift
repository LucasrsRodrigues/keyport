import AppUI
import SwiftUI

// O alvo do app é isto e as App Intents (Intents.swift). Telas, dados e cofre vivem no pacote (Sources/).
@main
struct KeyportApp: App {
    init() {
        SpotlightIndex.install()
    }

    var body: some Scene {
        MainScene()
    }
}
