import Foundation
import OTPKit

struct CLIError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

let usage = """
uso: otp <comando>

  code <otpauth://… | segredo-base32> [--at <unix>]   gera o código (e o próximo)
  make-qr <texto> <saida.png>                        gera um QR com o texto
  make-migration <saida.png>                         gera um QR de exportação do Google com 3 contas de teste
  scan <imagem>…                                     lê QR de imagens e mostra as contas
  screen                                             captura os monitores e lê os QR visíveis
"""

/// Segredo nunca aparece inteiro na saída.
func masked(_ secret: Data) -> String {
    let text = Base32.encode(secret)
    return String(text.prefix(4)) + "…(\(secret.count) bytes)"
}

func describe(_ account: OTPAccount, at date: Date = .now) -> String {
    let kind = switch account.kind {
    case .totp(let period): "TOTP \(period)s"
    case .hotp(let counter): "HOTP #\(counter)"
    case .steam: "Steam"
    }
    var line = "\(account.issuer ?? "—") · \(account.name) · \(kind) · \(account.algorithm.rawValue) · \(account.digits) díg. · segredo \(masked(account.secret))"
    line += "\n    código \(account.code(at: date))"
    if let remaining = account.secondsRemaining(at: date), let next = account.nextCode(at: date) {
        line += "  (expira em \(remaining)s · próximo \(next))"
    }
    return line
}

/// Interpreta o texto de um QR: otpauth://, otpauth-migration:// ou outra coisa.
func report(_ payload: String) {
    if payload.lowercased().hasPrefix("otpauth-migration://") {
        do {
            let batch = try GoogleMigration.decode(uri: payload)
            print("  exportação do Google · lote \(batch.batchIndex + 1) de \(batch.batchSize) · \(batch.accounts.count) contas")
            for account in batch.accounts { print("  • " + describe(account)) }
            for skipped in batch.skipped { print("  ⚠︎ ignorada: \(skipped)") }
        } catch {
            print("  ✗ exportação do Google inválida: \(error)")
        }
    } else if payload.lowercased().hasPrefix("otpauth://") {
        do { print("  • " + describe(try OTPAccount(uri: payload))) } catch { print("  ✗ otpauth inválido: \(error)") }
    } else {
        print("  (QR que não é de MFA: \(payload.prefix(60)))")
    }
}

func run(_ args: [String]) async throws {
    guard let command = args.first else { print(usage); return }
    switch command {
    case "code":
        guard args.count >= 2 else { throw CLIError(usage) }
        let input = args[1]
        let account = input.lowercased().hasPrefix("otpauth://")
            ? try OTPAccount(uri: input)
            : OTPAccount(name: "manual", secret: try Base32.decode(input).orThrow("segredo Base32 inválido"))
        var date = Date.now
        if let at = args.firstIndex(of: "--at"), at + 1 < args.count, let unix = TimeInterval(args[at + 1]) {
            date = Date(timeIntervalSince1970: unix)
        }
        print(describe(account, at: date))

    case "make-qr":
        guard args.count == 3 else { throw CLIError(usage) }
        try QR.savePNG(try QR.make(args[1]), to: args[2])
        print("QR salvo em \(args[2])")

    case "make-migration-batches":
        // Exportação do Google em 2 QRs (lotes), para testar a importação em lote.
        guard args.count == 2 else { throw CLIError(usage) }
        let a = [OTPAccount(issuer: "GitHub", name: "lucasrs", secret: Base32.decode("JBSWY3DPEHPK3PXP")!),
                 OTPAccount(issuer: "Discord", name: "lucasrs#0420", secret: Data((0..<10).map { UInt8($0 * 7) }))]
        let b = [OTPAccount(issuer: "Nubank", name: "teste", secret: Data((0..<20).map { UInt8($0) }), algorithm: .sha256, digits: 8),
                 OTPAccount(issuer: "Steam", name: "lucasrs_game", secret: Data((0..<10).map { UInt8($0 * 3 + 1) }))]
        for (i, accounts) in [a, b].enumerated() {
            let path = "\(args[1])-lote\(i + 1).png"
            try QR.savePNG(try QR.make(GoogleMigration.encode(accounts, batchSize: 2, batchIndex: i, batchID: 4242)), to: path)
            print("lote \(i + 1) de 2 salvo em \(path)")
        }

    case "make-migration":
        guard args.count == 2 else { throw CLIError(usage) }
        let accounts = [
            OTPAccount(issuer: "GitHub", name: "lucasrs", secret: Base32.decode("JBSWY3DPEHPK3PXP")!),
            OTPAccount(issuer: "Nubank", name: "teste", secret: Data((0..<20).map { UInt8($0) }), algorithm: .sha256, digits: 8),
            OTPAccount(issuer: "Discord", name: "lucasrs#0420", secret: Data((0..<10).map { UInt8($0 * 7) })),
        ]
        let uri = GoogleMigration.encode(accounts)
        try QR.savePNG(try QR.make(uri), to: args[1])
        print("QR de exportação (3 contas de teste) salvo em \(args[1])")

    case "scan":
        guard args.count >= 2 else { throw CLIError(usage) }
        for path in args.dropFirst() {
            let start = Date()
            let payloads = try QR.scan(try QR.load(path))
            print("\(path): \(payloads.count) QR em \(Int(Date().timeIntervalSince(start) * 1000)) ms")
            payloads.forEach(report)
        }

    case "screen":
        let start = Date()
        let shots = try await QR.captureDisplays()
        print("captura: \(shots.count) monitor(es) em \(Int(Date().timeIntervalSince(start) * 1000)) ms")
        for (name, image) in shots {
            let t = Date()
            let payloads = try QR.scan(image)
            print("\(name): \(payloads.count) QR · leitura em \(Int(Date().timeIntervalSince(t) * 1000)) ms")
            payloads.forEach(report)
        }

    default:
        print(usage)
    }
}

extension Optional {
    func orThrow(_ message: String) throws -> Wrapped {
        guard let self else { throw CLIError(message) }
        return self
    }
}

do {
    try await run(Array(CommandLine.arguments.dropFirst()))
} catch {
    FileHandle.standardError.write(Data("erro: \(error)\n".utf8))
    exit(1)
}
