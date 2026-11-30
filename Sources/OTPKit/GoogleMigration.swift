import Foundation

public enum GoogleMigrationError: Error, Equatable {
    case notMigrationURI
    case invalidBase64
    case malformedPayload
}

/// Exportação do Google Authenticator: `otpauth-migration://offline?data=<base64 de um protobuf>`.
/// Esquema (engenharia reversa pública):
///
///     MigrationPayload { repeated OtpParameters otp_parameters = 1; int32 version = 2;
///                        int32 batch_size = 3; int32 batch_index = 4; int32 batch_id = 5; }
///     OtpParameters    { bytes secret = 1; string name = 2; string issuer = 3;
///                        Algorithm algorithm = 4; DigitCount digits = 5; OtpType type = 6; int64 counter = 7; }
///
/// Algorithm: 0 não informado, 1 SHA1, 2 SHA256, 3 SHA512, 4 MD5. DigitCount: 0/1 seis, 2 oito. OtpType: 1 HOTP, 2 TOTP.
public enum GoogleMigration {
    public struct Batch: Sendable, Equatable {
        public var accounts: [OTPAccount]
        /// Contas que o Keyport não suporta (por exemplo MD5), com o motivo.
        public var skipped: [String]
        public var version: Int
        public var batchSize: Int
        public var batchIndex: Int
        public var batchID: Int
    }

    public static func decode(uri: String) throws -> Batch {
        guard let components = URLComponents(string: uri.trimmingCharacters(in: .whitespacesAndNewlines)),
              components.scheme?.lowercased() == "otpauth-migration",
              let raw = components.queryItems?.first(where: { $0.name == "data" })?.value
        else { throw GoogleMigrationError.notMigrationURI }
        // "+" às vezes chega como espaço; o padding às vezes falta.
        var base64 = raw.replacingOccurrences(of: " ", with: "+")
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        guard let data = Data(base64Encoded: base64) else { throw GoogleMigrationError.invalidBase64 }
        return try decode(payload: data)
    }

    public static func decode(payload: Data) throws -> Batch {
        var reader = ProtobufReader(payload)
        var batch = Batch(accounts: [], skipped: [], version: 0, batchSize: 1, batchIndex: 0, batchID: 0)
        while let (field, wire) = try reader.nextTag() {
            switch (field, wire) {
            case (1, .lengthDelimited):
                switch try parameters(try reader.bytes()) {
                case .success(let account): batch.accounts.append(account)
                case .failure(let reason): batch.skipped.append(reason)
                }
            case (2, .varint): batch.version = Int(try reader.varint())
            case (3, .varint): batch.batchSize = Int(try reader.varint())
            case (4, .varint): batch.batchIndex = Int(try reader.varint())
            case (5, .varint): batch.batchID = Int(truncatingIfNeeded: Int32(truncatingIfNeeded: try reader.varint()))
            default: try reader.skip(wire)
            }
        }
        return batch
    }

    private enum Parsed { case success(OTPAccount), failure(String) }

    private static func parameters(_ data: Data) throws -> Parsed {
        var reader = ProtobufReader(data)
        var secret = Data(), name = "", issuer = ""
        var algorithm: UInt64 = 0, digits: UInt64 = 0, type: UInt64 = 0, counter: UInt64 = 0
        while let (field, wire) = try reader.nextTag() {
            switch (field, wire) {
            case (1, .lengthDelimited): secret = try reader.bytes()
            case (2, .lengthDelimited): name = String(decoding: try reader.bytes(), as: UTF8.self)
            case (3, .lengthDelimited): issuer = String(decoding: try reader.bytes(), as: UTF8.self)
            case (4, .varint): algorithm = try reader.varint()
            case (5, .varint): digits = try reader.varint()
            case (6, .varint): type = try reader.varint()
            case (7, .varint): counter = try reader.varint()
            default: try reader.skip(wire)
            }
        }
        // Muitas exportações trazem "Emissor:conta" no nome.
        if let colon = name.firstIndex(of: ":") {
            let prefix = String(name[..<colon]).trimmingCharacters(in: .whitespaces)
            if issuer.isEmpty || issuer == prefix {
                issuer = prefix
                name = String(name[name.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            }
        }
        let label = issuer.isEmpty ? name : "\(issuer) (\(name))"
        guard !secret.isEmpty else { return .failure("\(label): sem segredo") }
        let alg: OTPAlgorithm
        switch algorithm {
        case 0, 1: alg = .sha1
        case 2: alg = .sha256
        case 3: alg = .sha512
        default: return .failure("\(label): algoritmo MD5 não suportado")
        }
        let kind: OTPKind = type == 1 ? .hotp(counter: counter) : .totp(period: 30)
        let account = OTPAccount(issuer: issuer.isEmpty ? nil : issuer, name: name, secret: secret,
                                 algorithm: alg, digits: digits == 2 ? 8 : 6, kind: kind)
        return .success(account)
    }

    /// Gera um URI de migração (usado nos testes e para criar QRs de teste).
    public static func encode(_ accounts: [OTPAccount], batchSize: Int = 1, batchIndex: Int = 0, batchID: Int = 0) -> String {
        var payload = ProtobufWriter()
        for account in accounts {
            var p = ProtobufWriter()
            p.bytes(1, account.secret)
            p.bytes(2, Data(account.name.utf8))
            if let issuer = account.issuer { p.bytes(3, Data(issuer.utf8)) }
            let algorithm: UInt64 = switch account.algorithm { case .sha1: 1; case .sha256: 2; case .sha512: 3 }
            p.varint(4, algorithm)
            p.varint(5, account.digits == 8 ? 2 : 1)
            switch account.kind {
            case .hotp(let counter): p.varint(6, 1); p.varint(7, counter)
            case .totp, .steam: p.varint(6, 2)
            }
            payload.bytes(1, p.data)
        }
        payload.varint(2, 1)
        payload.varint(3, UInt64(batchSize))
        payload.varint(4, UInt64(batchIndex))
        payload.varint(5, UInt64(UInt32(truncatingIfNeeded: batchID)))
        var components = URLComponents()
        components.scheme = "otpauth-migration"
        components.host = "offline"
        components.percentEncodedQueryItems = [URLQueryItem(
            name: "data",
            value: payload.data.base64EncodedString()
                .addingPercentEncoding(withAllowedCharacters: .alphanumerics))]
        return components.string ?? ""
    }
}
