import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import DesignSystem
import SwiftUI
import Vault

/// Conta pronta para mostrar como QR (Figma 08). Só existe enquanto a sheet está aberta.
public struct TransferQR: Identifiable, Equatable {
    public let id = UUID()
    public let accountID: UUID
    public let title: String
    public let subtitle: String
    let uri: String
}

/// Gera o QR localmente (CoreImage), sem suavizar os módulos.
enum QRCodeImage {
    static func make(_ text: String, scale: CGFloat = 10) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: output.extent.width, height: output.extent.height))
    }
}

extension AppServices {
    /// Mostrar QR para transferir (Figma 08 [1]): sempre pede Touch ID, em qualquer grupo.
    public func showTransferQR(_ record: AccountRecord) async {
        if isLocked, !(await unlock()) { return }
        guard await authenticator.authenticate(reason: "mostrar o QR de \(record.title)") else {
            show(message: "QR não mostrado", detail: "Touch ID cancelado", systemImage: "exclamationmark.triangle")
            return
        }
        do {
            let otp = try library.otp(for: record)
            transferQR = TransferQR(accountID: record.id, title: record.title,
                                    subtitle: [record.subtitle, record.email].filter { !$0.isEmpty }.joined(separator: " · "),
                                    uri: otp.uri)
        } catch {
            show(message: "Não foi possível ler o segredo", detail: "\(error)", systemImage: "exclamationmark.triangle")
        }
    }
}

/// Sheet “Transferir conta” (Figma 08): QR com o segredo, 45 s, fora de gravações, fecha ao trocar de app ou bloquear.
struct TransferQRSheet: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    let transfer: TransferQR
    static let lifetime = 45

    @State private var remaining = Self.lifetime
    @State private var confirmCopy = false
    @State private var image: NSImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ServiceIcon(title: transfer.title, color: IssuerCatalog.color(for: transfer.title) ?? DS.accent, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Transferir conta").font(.title3.weight(.semibold))
                    if !transfer.subtitle.isEmpty || !transfer.title.isEmpty {
                        Text([transfer.title, transfer.subtitle].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(DS.Label.secondary).lineLimit(1)
                    }
                }
            }

            VStack(spacing: 8) {
                Group {
                    if let image {
                        Image(nsImage: image).interpolation(.none).resizable().scaledToFit()
                    } else {
                        ProgressView()
                    }
                }
                .frame(width: 220, height: 220)
                .padding(14)
                .background(.white, in: RoundedRectangle(cornerRadius: DS.Radius.l))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.l).strokeBorder(DS.separator, lineWidth: 0.5))
                .accessibilityLabel("QR code da conta")

                Text("Escaneie no celular ou no app de um colega").font(.callout).foregroundStyle(DS.Label.secondary)
                HStack(spacing: 6) {
                    TimerRing(remaining: remaining, period: Self.lifetime, lineWidth: 2.5).frame(width: 14, height: 14)
                    Text("Fecha sozinho em \(remaining)s").font(.callout.monospacedDigit()).foregroundStyle(DS.Label.secondary)
                }
            }
            .frame(maxWidth: .infinity)

            Label("Quem tiver este QR gera os seus códigos. O QR leva só o segredo (otpauth://) — e-mail, senha e códigos de recuperação não vão junto.",
                  systemImage: "exclamationmark.triangle")
                .font(.callout)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Status.dangerSoft, in: RoundedRectangle(cornerRadius: DS.Radius.m))

            HStack {
                Button("Copiar link otpauth://") { confirmCopy = true }.buttonStyle(.link)
                Spacer()
                Button("Fechar") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 380)
        // Fora de gravações e compartilhamento de tela, sempre (Figma 08 [3]).
        .background(WindowAccessor { $0.sharingType = .none })
        .task { image = QRCodeImage.make(transfer.uri) }
        .task {
            while remaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                remaining -= 1
            }
            dismiss()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in dismiss() }
        .onChange(of: services.isLocked) { if services.isLocked { dismiss() } }
        .confirmationDialog("Copiar o link com o segredo?", isPresented: $confirmCopy) {
            Button("Copiar link") {
                // Marcado como sensível e limpo em 30 s (Figma 08 [4]).
                Clipboard.copy(transfer.uri, clearAfter: 30)
                services.show(message: "Link otpauth:// copiado", detail: "limpa em 30s", systemImage: "link")
            }
        } message: {
            Text("Qualquer app que ler a área de transferência nos próximos 30 s consegue gerar os códigos desta conta.")
        }
    }
}
