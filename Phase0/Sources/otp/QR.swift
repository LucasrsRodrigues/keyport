import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers
import Vision

enum QR {
    /// Todos os QR codes encontrados na imagem (texto de cada um).
    static func scan(_ image: CGImage) throws -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap(\.payloadStringValue)
    }

    static func load(_ path: String) throws -> CGImage {
        let url = URL(fileURLWithPath: path)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw CLIError("não consegui abrir a imagem \(path)") }
        return image
    }

    static func make(_ text: String, scale: CGFloat = 10) throws -> CGImage {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .composited(over: CIImage(color: .white).cropped(to: CGRect(x: -40, y: -40,
                width: (filter.outputImage!.extent.width * scale) + 80, height: (filter.outputImage!.extent.height * scale) + 80))),
              let image = CIContext().createCGImage(output, from: output.extent)
        else { throw CLIError("falha ao gerar o QR") }
        return image
    }

    static func savePNG(_ image: CGImage, to path: String) throws {
        let url = URL(fileURLWithPath: path)
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CLIError("não consegui criar \(path)")
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { throw CLIError("falha ao salvar \(path)") }
    }

    /// Captura cada monitor (ScreenCaptureKit) e devolve as imagens em resolução nativa.
    /// Na primeira vez o macOS pede a permissão de Gravação de Tela para o app que roda o comando.
    static func captureDisplays() async throws -> [(name: String, image: CGImage)] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        var shots: [(String, CGImage)] = []
        for display in content.displays {
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            let scale = CGFloat(filter.pointPixelScale)
            config.width = Int(CGFloat(display.width) * scale)
            config.height = Int(CGFloat(display.height) * scale)
            config.showsCursor = false
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            shots.append(("monitor \(display.displayID) (\(config.width)×\(config.height))", image))
        }
        return shots
    }
}
