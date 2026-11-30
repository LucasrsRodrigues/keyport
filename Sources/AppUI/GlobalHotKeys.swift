import AppKit
import Carbon.HIToolbox

/// Atalhos que funcionam com o app em segundo plano (Figma 02 [1]). Vindo do Shellport.
/// O RegisterEventHotKey do Carbon não pede a permissão de Acessibilidade, diferente de
/// monitorar o teclado inteiro: o sistema só avisa quando a combinação exata é apertada.
@MainActor
final class GlobalHotKeys {
    static let shared = GlobalHotKeys()

    struct Combo: Hashable {
        let keyCode: UInt32
        let modifiers: UInt32
        /// ⌘⇧2 abre o launcher (padrão; dá para trocar em Ajustes → Atalhos).
        static let defaultLauncher = Combo(keyCode: UInt32(kVK_ANSI_2), modifiers: UInt32(cmdKey | shiftKey))

        /// Combinação salva nos Ajustes.
        static var launcher: Combo {
            let d = UserDefaults.standard
            guard let code = d.object(forKey: AppSettings.launcherKeyCode) as? Int,
                  let mods = d.object(forKey: AppSettings.launcherModifiers) as? Int else { return defaultLauncher }
            return Combo(keyCode: UInt32(code), modifiers: UInt32(mods))
        }

        /// Converte um NSEvent de tecla (gravador de atalho). Exige ⌘, ⌃ ou ⌥.
        static func from(_ event: NSEvent) -> Combo? {
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard !flags.isDisjoint(with: [.command, .control, .option]) else { return nil }
            var mods = 0
            if flags.contains(.command) { mods |= cmdKey }
            if flags.contains(.shift) { mods |= shiftKey }
            if flags.contains(.option) { mods |= optionKey }
            if flags.contains(.control) { mods |= controlKey }
            return Combo(keyCode: UInt32(event.keyCode), modifiers: UInt32(mods))
        }

        /// Texto do atalho: símbolos na ordem do macOS (⌃⌥⇧⌘) + tecla.
        func display(key: String) -> String {
            var s = ""
            if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
            if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
            if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
            if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
            return s + key
        }
    }

    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var handlers: [UInt32: @MainActor () -> Void] = [:]
    private var installed = false
    /// Combinações que outro app já tinha registrado (o registro falha).
    private(set) var conflicts: Set<Combo> = []

    /// Registra; devolve false se a combinação já é de outro app.
    @discardableResult
    func register(_ id: UInt32, _ combo: Combo, handler: @escaping @MainActor () -> Void) -> Bool {
        installHandlerIfNeeded()
        unregister(id)
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: OSType(0x4B59_5054), id: id) // "KYPT"
        let status = RegisterEventHotKey(combo.keyCode, combo.modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else {
            conflicts.insert(combo)
            return false
        }
        conflicts.remove(combo)
        refs[id] = ref
        handlers[id] = handler
        return true
    }

    func unregister(_ id: UInt32) {
        if let ref = refs.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
        handlers[id] = nil
    }

    func unregister(where predicate: (UInt32) -> Bool) {
        for id in refs.keys where predicate(id) { unregister(id) }
    }

    fileprivate func fire(_ id: UInt32) { handlers[id]?() }

    private func installHandlerIfNeeded() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            let id = hk.id
            DispatchQueue.main.async { MainActor.assumeIsolated { GlobalHotKeys.shared.fire(id) } }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
