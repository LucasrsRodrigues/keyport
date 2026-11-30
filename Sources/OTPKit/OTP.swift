import CryptoKit
import Foundation

public enum OTPAlgorithm: String, Sendable, CaseIterable, Codable {
    case sha1 = "SHA1"
    case sha256 = "SHA256"
    case sha512 = "SHA512"
}

public enum OTPKind: Sendable, Equatable, Codable {
    /// RFC 6238. `period` em segundos (30 ou 60 na prática).
    case totp(period: Int)
    /// RFC 4226. O contador avança a cada uso.
    case hotp(counter: UInt64)
    /// Steam Guard: TOTP SHA1 de 30s, 5 caracteres de um alfabeto próprio.
    case steam

    public var period: Int? {
        switch self {
        case .totp(let period): period
        case .steam: 30
        case .hotp: nil
        }
    }
}

/// Uma conta MFA. Só o que é necessário para gerar códigos; nome do grupo, credenciais etc. ficam no app.
public struct OTPAccount: Sendable, Equatable, Codable {
    public var issuer: String?
    public var name: String
    public var secret: Data
    public var algorithm: OTPAlgorithm
    public var digits: Int
    public var kind: OTPKind

    public init(issuer: String? = nil, name: String, secret: Data, algorithm: OTPAlgorithm = .sha1, digits: Int = 6, kind: OTPKind = .totp(period: 30)) {
        self.issuer = issuer
        self.name = name
        self.secret = secret
        self.algorithm = algorithm
        self.digits = kind == .steam ? 5 : digits
        self.kind = kind
    }

    /// Código válido no instante `date`. Para HOTP usa o contador guardado.
    public func code(at date: Date = .now) -> String {
        switch kind {
        case .totp(let period):
            OTP.hotp(secret: secret, counter: OTP.counter(at: date, period: period), algorithm: algorithm, digits: digits)
        case .hotp(let counter):
            OTP.hotp(secret: secret, counter: counter, algorithm: algorithm, digits: digits)
        case .steam:
            OTP.steam(secret: secret, counter: OTP.counter(at: date, period: 30))
        }
    }

    /// Código do próximo período (para o “próximo” nos últimos segundos). `nil` para HOTP.
    public func nextCode(at date: Date = .now) -> String? {
        guard let period = kind.period else { return nil }
        return code(at: date.addingTimeInterval(TimeInterval(period)))
    }

    /// Segundos até o código atual expirar. `nil` para HOTP.
    public func secondsRemaining(at date: Date = .now) -> Int? {
        kind.period.map { OTP.secondsRemaining(at: date, period: $0) }
    }
}

public enum OTP {
    /// Valor de 31 bits depois do “dynamic truncation” da RFC 4226, seção 5.3.
    public static func truncatedValue(secret: Data, counter: UInt64, algorithm: OTPAlgorithm) -> UInt32 {
        var bigEndian = counter.bigEndian
        let message = Data(bytes: &bigEndian, count: MemoryLayout<UInt64>.size)
        let key = SymmetricKey(data: secret)
        let mac: [UInt8] = switch algorithm {
        case .sha1: Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: key))
        case .sha256: Array(HMAC<SHA256>.authenticationCode(for: message, using: key))
        case .sha512: Array(HMAC<SHA512>.authenticationCode(for: message, using: key))
        }
        let offset = Int(mac[mac.count - 1] & 0x0F)
        return (UInt32(mac[offset] & 0x7F) << 24)
            | (UInt32(mac[offset + 1]) << 16)
            | (UInt32(mac[offset + 2]) << 8)
            | UInt32(mac[offset + 3])
    }

    public static func hotp(secret: Data, counter: UInt64, algorithm: OTPAlgorithm = .sha1, digits: Int = 6) -> String {
        let value = truncatedValue(secret: secret, counter: counter, algorithm: algorithm)
        var modulus: UInt32 = 1
        for _ in 0..<digits { modulus &*= 10 }
        let code = String(value % modulus)
        return String(repeating: "0", count: max(0, digits - code.count)) + code
    }

    private static let steamAlphabet = Array("23456789BCDFGHJKMNPQRTVWXY")

    public static func steam(secret: Data, counter: UInt64) -> String {
        var value = truncatedValue(secret: secret, counter: counter, algorithm: .sha1)
        var output = ""
        for _ in 0..<5 {
            output.append(steamAlphabet[Int(value % UInt32(steamAlphabet.count))])
            value /= UInt32(steamAlphabet.count)
        }
        return output
    }

    public static func counter(at date: Date, period: Int) -> UInt64 {
        UInt64(max(0, date.timeIntervalSince1970.rounded(.down))) / UInt64(period)
    }

    public static func secondsRemaining(at date: Date, period: Int) -> Int {
        let elapsed = Int(date.timeIntervalSince1970.rounded(.down)) % period
        return period - elapsed
    }
}
