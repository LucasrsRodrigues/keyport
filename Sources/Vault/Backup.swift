import CommonCrypto
import CryptoKit
import Foundation

/// Conteúdo de um backup `.keyportbackup` (antes de cifrar). Inclui segredos: só existe em memória.
public struct BackupPayload: Codable, Equatable, Sendable {
    public struct Group: Codable, Equatable, Sendable {
        public var id: UUID
        public var name: String
        public var colorName: String
        public var iconName: String
        public var order: Int
        public var protection: String
        public var showInMenuBar: Bool
        public var showInSpotlight: Bool
        public var blurCodesUntilHover: Bool
        /// Onda 9 (opcional: backups antigos não têm).
        public var defaultValidityDays: Int?
    }

    public struct Account: Codable, Equatable, Sendable {
        public var id: UUID
        public var groupID: UUID?
        /// `otpauth://` com o segredo e os parâmetros (contador do HOTP incluso).
        public var uri: String
        public var issuer: String
        public var name: String
        public var email: String
        public var url: String
        public var notes: String
        public var password: String?
        public var recoveryCodes: [RecoveryCode]?
        public var isFavorite: Bool
        public var archived: Bool
        public var order: Int
        public var createdAt: Date
        /// Onda 9 (opcionais: backups antigos não têm).
        public var client: String?
        public var expiresAt: Date?
    }

    public var groups: [Group]
    public var accounts: [Account]
}

public enum BackupError: Error, Equatable, CustomStringConvertible {
    case notABackup
    case unsupportedVersion(Int)
    case wrongPassword
    case weakPassword

    public var description: String {
        switch self {
        case .notABackup: "o arquivo não é um backup do Keyport"
        case .unsupportedVersion(let v): "backup da versão \(v), mais nova que este app"
        case .wrongPassword: "senha errada (ou arquivo corrompido)"
        case .weakPassword: "use uma senha de pelo menos 8 caracteres"
        }
    }
}

/// Arquivo `.keyportbackup`: JSON com os parâmetros da derivação e o conteúdo cifrado (AES-GCM).
/// A chave vem da senha via PBKDF2-HMAC-SHA256 (CommonCrypto) — scrypt não existe nos frameworks da Apple.
public enum BackupCrypto {
    public static let fileExtension = "keyportbackup"
    public static let defaultIterations = 600_000
    public static let minimumPasswordLength = 8

    struct Envelope: Codable {
        var format = "keyport-backup"
        var version = 1
        var kdf = "PBKDF2-HMAC-SHA256"
        var iterations: Int
        var salt: Data
        var cipher = "AES-256-GCM"
        /// nonce + texto cifrado + tag (formato `combined` do CryptoKit).
        var sealed: Data
        var createdAt: Date
    }

    static func deriveKey(password: String, salt: Data, iterations: Int) -> SymmetricKey {
        var key = [UInt8](repeating: 0, count: 32)
        let passwordBytes = Array(password.utf8)
        salt.withUnsafeBytes { saltPtr in
            _ = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                                     passwordBytes.map { Int8(bitPattern: $0) }, passwordBytes.count,
                                     saltPtr.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                     CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(iterations),
                                     &key, key.count)
        }
        return SymmetricKey(data: key)
    }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    public static func seal(_ payload: BackupPayload, password: String, iterations: Int = defaultIterations, date: Date = .now) throws -> Data {
        guard password.count >= minimumPasswordLength else { throw BackupError.weakPassword }
        var salt = Data(count: 16)
        _ = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        let key = deriveKey(password: password, salt: salt, iterations: iterations)
        let plain = try encoder.encode(payload)
        let sealed = try AES.GCM.seal(plain, using: key)
        guard let combined = sealed.combined else { throw BackupError.notABackup }
        return try encoder.encode(Envelope(iterations: iterations, salt: salt, sealed: combined, createdAt: date))
    }

    public static func open(_ data: Data, password: String) throws -> BackupPayload {
        guard let envelope = try? decoder.decode(Envelope.self, from: data), envelope.format == "keyport-backup" else {
            throw BackupError.notABackup
        }
        guard envelope.version <= 1 else { throw BackupError.unsupportedVersion(envelope.version) }
        let key = deriveKey(password: password, salt: envelope.salt, iterations: envelope.iterations)
        guard let box = try? AES.GCM.SealedBox(combined: envelope.sealed),
              let plain = try? AES.GCM.open(box, using: key) else { throw BackupError.wrongPassword }
        return try decoder.decode(BackupPayload.self, from: plain)
    }
}
