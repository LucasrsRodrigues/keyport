import AppKit
import SwiftUI

/// Dá acesso à NSWindow que contém a view (para registrar a janela principal e ajustar propriedades).
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { if let window = view.window { onWindow(window) } }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

extension View {
    /// Esconde a janela de gravações e compartilhamento de tela (Figma 01 [12]), conforme os Ajustes.
    func hiddenFromScreenCapture() -> some View {
        background(WindowAccessor { window in
            window.sharingType = AppSettings.flag(AppSettings.hideFromCapture) ? .none : .readOnly
        })
    }
}
