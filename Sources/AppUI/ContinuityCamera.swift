import AppKit
import SwiftUI

/// “Câmera do iPhone” (Figma 03): botão que abre o menu de Continuity Camera do sistema
/// (Tirar Foto / Digitalizar Documentos no iPhone ou iPad) e devolve a foto para ler o QR.
struct ContinuityCameraButton: NSViewRepresentable {
    let title: String
    let onImage: (CGImage) -> Void

    func makeNSView(context: Context) -> CameraImportButton {
        let button = CameraImportButton(title: title, target: nil, action: nil)
        button.target = button
        button.action = #selector(CameraImportButton.showDeviceMenu)
        button.bezelStyle = .push
        button.onImage = onImage
        return button
    }

    func updateNSView(_ button: CameraImportButton, context: Context) {
        button.title = title
        button.onImage = onImage
    }
}

/// Responder que aceita imagens de “Importar do iPhone ou iPad” (NSServicesMenuRequestor).
final class CameraImportButton: NSButton, @MainActor NSServicesMenuRequestor {
    var onImage: ((CGImage) -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?) -> Any? {
        if sendType == nil, let returnType, NSImage.imageTypes.contains(returnType.rawValue) { return self }
        return super.validRequestor(forSendType: sendType, returnType: returnType)
    }

    func readSelection(from pasteboard: NSPasteboard) -> Bool {
        guard let image = NSImage(pasteboard: pasteboard)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return false }
        onImage?(image)
        return true
    }

    func writeSelection(to pasteboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool { false }

    /// O sistema preenche o item com os aparelhos próximos (mesmo Apple ID, Wi-Fi e Bluetooth ligados).
    @objc func showDeviceMenu() {
        window?.makeFirstResponder(self)
        let menu = NSMenu()
        let item = NSMenuItem(title: "Importar do iPhone ou iPad", action: nil, keyEquivalent: "")
        item.identifier = NSMenuItem.importFromDeviceIdentifier
        menu.addItem(item)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.height + 4), in: self)
    }
}
