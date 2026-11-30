import AppKit
import OTPKit
import Vault

extension AppSettings {
    /// Ao ativar o app, oferecer QR/otpauth copiado (Ajustes → Geral). Padrão: ligado.
    public static let offerClipboardQR = "general.offerClipboardQR"
}

/// “Adicionar conta copiada?” (Figma 03 [3]): o que foi encontrado na área de transferência.
public struct ClipboardOffer: Equatable, Identifiable {
    public let id = UUID()
    /// Links `otpauth://` ou `otpauth-migration://` ainda não cadastrados.
    public let payloads: [String]
    public let summary: String
    public var isMigration: Bool { payloads.contains { $0.lowercased().hasPrefix("otpauth-migration://") } }

    /// Decide se vale oferecer: só links de MFA, e nunca uma conta que já está no cofre.
    public static func evaluate(_ candidates: [String], isKnown: (Data) -> Bool) -> ClipboardOffer? {
        var payloads: [String] = []
        var names: [String] = []
        for raw in candidates {
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = text.lowercased()
            if lower.hasPrefix("otpauth-migration://") {
                payloads.append(text)
                names.append("exportação do Google Authenticator")
            } else if lower.hasPrefix("otpauth://"), let account = try? OTPAccount(uri: text), !isKnown(account.secret) {
                payloads.append(text)
                names.append([account.issuer, account.name].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
            }
        }
        guard !payloads.isEmpty else { return nil }
        let summary = payloads.count == 1 ? names[0] : "\(payloads.count) contas"
        return ClipboardOffer(payloads: payloads, summary: summary.isEmpty ? "conta MFA" : summary)
    }
}

extension AppServices {
    /// Olha a área de transferência ao ativar o app. Nada roda em segundo plano (Figma 03 [3]).
    func startClipboardWatch() {
        clipboardObserver = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkClipboard() }
        }
    }

    func checkClipboard(_ pasteboard: NSPasteboard = .general) {
        guard AppSettings.flag(AppSettings.offerClipboardQR), !isLocked else { return }
        let count = pasteboard.changeCount
        // Mesma cópia de antes, ou foi o próprio Keyport que copiou (código, link do QR…).
        guard count != lastClipboardCheck, count != Clipboard.lastOwnChangeCount else { return }
        lastClipboardCheck = count
        let types = pasteboard.types ?? []
        if types.contains(.string), let text = pasteboard.string(forType: .string), text.lowercased().hasPrefix("otpauth") {
            offer(from: [text])
        } else if types.contains(where: { $0 == .png || $0 == .tiff || $0 == .fileURL }) {
            let images = QRScanner.images(from: pasteboard)
            guard !images.isEmpty else { return }
            Task { offer(from: await QRScanner.scanInBackground(images)) }
        }
    }

    func offer(from payloads: [String]) {
        let offer = ClipboardOffer.evaluate(payloads) { library.findDuplicate(secret: $0) != nil }
        clipboardOffer = offer
    }
}
