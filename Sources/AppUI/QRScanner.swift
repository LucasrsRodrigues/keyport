import AppKit
import ImageIO
import ScreenCaptureKit
import Vision

public enum QRScanError: Error, CustomStringConvertible {
    case screenPermission
    case capture(String)

    public var description: String {
        switch self {
        case .screenPermission:
            "O Keyport precisa da permissão de Gravação de Tela para ler o QR. Ajustes do Sistema → Privacidade e Segurança → Gravação de Tela."
        case .capture(let detail):
            "Não foi possível capturar a tela: \(detail)"
        }
    }
}

/// Lê QR codes da tela (ScreenCaptureKit + Vision), de imagens e da área de transferência. Validado na Fase 0.
public enum QRScanner {
    /// Textos de todos os QR codes encontrados na imagem.
    public static func scan(_ image: CGImage) -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap(\.payloadStringValue)
    }

    /// Lê fora do MainActor (a primeira chamada do Vision leva ~700 ms).
    public static func scanInBackground(_ images: [CGImage]) async -> [String] {
        return await Task.detached(priority: .userInitiated) {
            unique(images.flatMap(scan))
        }.value
    }

    /// Captura todos os monitores (sem as janelas do Keyport) e devolve os QR visíveis.
    /// Na primeira vez o macOS pede a permissão de Gravação de Tela.
    @MainActor
    public static func scanScreen() async throws -> [String] {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw QRScanError.screenPermission
        }
        let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        var images: [CGImage] = []
        for display in content.displays {
            let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
            let config = SCStreamConfiguration()
            let scale = CGFloat(filter.pointPixelScale)
            config.width = Int(CGFloat(display.width) * scale)
            config.height = Int(CGFloat(display.height) * scale)
            config.showsCursor = false
            do {
                images.append(try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config))
            } catch {
                throw QRScanError.capture(error.localizedDescription)
            }
        }
        return await scanInBackground(images)
    }

    public static func image(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// Imagens copiadas (print, foto) na área de transferência.
    @MainActor
    public static func images(from pasteboard: NSPasteboard = .general) -> [CGImage] {
        let objects = pasteboard.readObjects(forClasses: [NSImage.self, NSURL.self], options: [.urlReadingFileURLsOnly: true]) ?? []
        return objects.compactMap { object in
            if let url = object as? URL { return image(at: url) }
            if let nsImage = object as? NSImage { return nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) }
            return nil
        }
    }

    static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }

    /// Abre Ajustes do Sistema na lista de Gravação de Tela.
    @MainActor
    public static func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
