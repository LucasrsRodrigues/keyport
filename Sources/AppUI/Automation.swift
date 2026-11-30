import AppKit
import ApplicationServices
import CoreGraphics

/// Permissão de Acessibilidade: necessária para colar (⌃⌘V na sequência) e “Digitar código”.
public enum Accessibility {
    public static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Mostra o pedido do sistema (uma vez) e devolve o estado atual.
    @discardableResult
    public static func requestIfNeeded() -> Bool {
        // Valor de kAXTrustedCheckOptionPrompt (a constante global não é concurrency-safe no Swift 6).
        let key = "AXTrustedCheckOptionPrompt"
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    @MainActor
    public static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Teclado sintético (CGEvent) para o app que está em foco. Os modificadores vão explícitos, para
/// que o ⌃ ainda pressionado do ⌃⌘V não vire ⌃⌘V de novo no outro app.
enum Keystrokes {
    private static let vKey: CGKeyCode = 0x09

    /// ⌘V no app em foco.
    static func paste() {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: vKey, keyDown: down)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }

    /// Digita o texto caractere a caractere (para sites que bloqueiam colar).
    static func type(_ text: String) async {
        let source = CGEventSource(stateID: .hidSystemState)
        for unit in text.utf16 {
            var char = unit
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
                event?.flags = []
                event?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &char)
                event?.post(tap: .cghidEventTap)
            }
            try? await Task.sleep(for: .milliseconds(12))
        }
    }
}
