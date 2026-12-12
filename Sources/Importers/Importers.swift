import CryptoKit
import Foundation
import OTPKit

/// Uma conta lida de outro app: o MFA e, quando o app guarda, as credenciais (Bitwarden, 1Password).
public struct ImportedAccount: Sendable, Equatable {
    public var otp: OTPAccount
    public var email: String = ""
    public var password: String?
    public var url: String = ""
    public var notes: String = ""

    public init(otp: OTPAccount, email: String = "", password: String? = nil, url: String = "", notes: String = "") {
        self.otp = otp
        self.email = email
        self.password = password
        self.url = url
        self.notes = notes
    }
}

public enum ImportFormat: String, Sendable, CaseIterable {
    case proton = "Proton Authenticator"
    case twoFAS = "2FAS"
    case aegis = "Aegis"
    case ente = "Ente Auth"
    case bitwarden = "Bitwarden"
    case onePassword = "1Password"
    case sekura = "Sekura"
    case text = "Lista de links otpauth://"
}

public struct ImportResult: Sendable, Equatable {
    public var format: ImportFormat
    public var accounts: [ImportedAccount]
    /// Entradas que não viraram conta (tipo não suportado, segredo inválido…), com o motivo.
    public var skipped: [String]

    public init(format: ImportFormat, accounts: [ImportedAccount], skipped: [String]) {
        self.format = format
        self.accounts = accounts
        self.skipped = skipped
    }
}

public enum ImportError: Error, Equatable, CustomStringConvertible {
    case needsPassword(ImportFormat)
    case wrongPassword
    case unrecognized
    case unsupported(String)
    case empty

    public var description: String {
        switch self {
        case .needsPassword(let f): "O arquivo do \(f.rawValue) está protegido por senha."
        case .wrongPassword: "Senha errada (ou arquivo corrompido)."
        case .unrecognized: "Não reconheci o arquivo. Use a exportação do Proton, 2FAS, Aegis, Ente, Bitwarden, Sekura (.json) ou 1Password (.1pux)."
        case .unsupported(let why): why
        case .empty: "O arquivo não tem nenhuma conta com MFA."
        }
    }
}

/// Lê exportações de outros autenticadores. Formatos documentados publicamente por cada app;
/// nada sai do Mac e o arquivo original não é guardado.
public enum Importers {
    public static func read(_ data: Data, password: String? = nil) throws -> ImportResult {
        if data.starts(with: [0x50, 0x4B, 0x03, 0x04]) {
            return try OnePassword.read(zip: data)
        }
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let result: ImportResult
            if Importers.string(object["app"]).lowercased() == "sekura" {
                result = try Sekura.read(object, password: password)
            } else if object["servicesEncrypted"] != nil || object["services"] != nil {
                result = try TwoFAS.read(object, password: password)
            } else if object["header"] != nil, object["db"] != nil {
                result = try Aegis.read(object, password: password)
            } else if object["items"] != nil || object["passwordProtected"] != nil || object["encKeyValidation_DO_NOT_EDIT"] != nil {
                result = try Bitwarden.read(object, password: password)
            } else if object["kdfParams"] != nil || object["encryptedData"] != nil {
                throw ImportError.unsupported("Exportação cifrada do Ente (Argon2) não é suportada: no Ente, exporte sem senha (texto) e importe esse arquivo.")
            } else if object["entries"] != nil || object["content"] != nil {
                result = try Proton.read(object)
            } else {
                result = ImportResult(format: .text, accounts: [], skipped: [])
            }
            return try nonEmpty(result.accounts.isEmpty ? merge(result, text(data, format: result.format)) : result)
        }
        return try nonEmpty(text(data, format: .ente))
    }

    private static func nonEmpty(_ result: ImportResult) throws -> ImportResult {
        guard !result.accounts.isEmpty || !result.skipped.isEmpty else { throw ImportError.empty }
        return result
    }

    private static func merge(_ a: ImportResult, _ b: ImportResult) -> ImportResult {
        ImportResult(format: a.format, accounts: a.accounts + b.accounts, skipped: a.skipped + b.skipped)
    }

    /// Qualquer `otpauth://` no texto (Ente Auth em texto, listas exportadas à mão).
    static func text(_ data: Data, format: ImportFormat) -> ImportResult {
        let text = String(decoding: data, as: UTF8.self)
        var accounts: [ImportedAccount] = []
        var skipped: [String] = []
        let pattern = /otpauth:\/\/[^\s"'<>,]+/
        for match in text.matches(of: pattern) {
            let uri = String(match.output)
            do { accounts.append(ImportedAccount(otp: try OTPAccount(uri: uri))) } catch { skipped.append("link inválido (\(uri.prefix(40))…)") }
        }
        return ImportResult(format: accounts.isEmpty ? .text : format, accounts: accounts, skipped: skipped)
    }

    // MARK: Ajudantes

    static func string(_ value: Any?) -> String { (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" }
    static func int(_ value: Any?, _ fallback: Int) -> Int { (value as? Int) ?? (value as? String).flatMap(Int.init) ?? fallback }

    static func hex(_ string: String) -> Data? {
        var data = Data(capacity: string.count / 2)
        var index = string.startIndex
        while index < string.endIndex {
            let next = string.index(index, offsetBy: 2, limitedBy: string.endIndex) ?? string.endIndex
            guard let byte = UInt8(string[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        return data
    }

    static func algorithm(_ raw: Any?) -> OTPAlgorithm { OTPAlgorithm(rawValue: string(raw).uppercased()) ?? .sha1 }

    /// Monta uma conta a partir de campos soltos; devolve nil se o segredo não for Base32.
    static func account(issuer: String, name: String, secret: String, type: String, algorithm: OTPAlgorithm,
                        digits: Int, period: Int, counter: Int) -> OTPAccount? {
        guard let data = Base32.decode(secret), !data.isEmpty else { return nil }
        let kind: OTPKind = switch type.lowercased() {
        case "hotp": .hotp(counter: UInt64(max(0, counter)))
        case "steam": .steam
        default: .totp(period: period > 0 ? period : 30)
        }
        return OTPAccount(issuer: issuer.isEmpty ? nil : issuer, name: name, secret: data, algorithm: algorithm,
                          digits: (5...10).contains(digits) ? digits : 6, kind: kind)
    }

    /// Campo TOTP de gerenciadores de senha: link otpauth://, steam://SEGREDO ou o segredo puro.
    static func totpField(_ raw: String, issuer: String, name: String) -> OTPAccount? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.lowercased().hasPrefix("otpauth://") {
            guard var otp = try? OTPAccount(uri: value) else { return nil }
            if otp.issuer == nil, !issuer.isEmpty { otp.issuer = issuer }
            if otp.name.isEmpty { otp.name = name }
            return otp
        }
        if value.lowercased().hasPrefix("steam://") {
            return account(issuer: issuer.isEmpty ? "Steam" : issuer, name: name, secret: String(value.dropFirst(8)), type: "steam",
                           algorithm: .sha1, digits: 5, period: 30, counter: 0)
        }
        return account(issuer: issuer, name: name, secret: value, type: "totp", algorithm: .sha1, digits: 6, period: 30, counter: 0)
    }
}

// MARK: - Sekura

/// `{"app":"sekura","version":1,"encrypted":true,"kdf":"pbkdf2-sha256","iterations":…,"salt":b64,"data":b64}`.
/// O formato não é documentado: a chave é PBKDF2-SHA256 (32 bytes) e `data` é a caixa “combined” do
/// CryptoKit (nonce 12 + cifrado + tag 16), em AES-GCM ou ChaCha20-Poly1305. O conteúdo é lido de forma
/// genérica: links otpauth:// ou objetos com `secret`.
enum Sekura {
    static func read(_ object: [String: Any], password: String?) throws -> ImportResult {
        let payload: Data
        if object["encrypted"] as? Bool == true {
            guard let password, !password.isEmpty else { throw ImportError.needsPassword(.sekura) }
            guard let salt = Data(base64Encoded: Importers.string(object["salt"])),
                  let sealed = Data(base64Encoded: Importers.string(object["data"])), sealed.count > 28 else {
                throw ImportError.unrecognized
            }
            let kdf = Importers.string(object["kdf"]).lowercased()
            guard kdf.isEmpty || kdf == "pbkdf2-sha256" else { throw ImportError.unsupported("Backup do Sekura com \(kdf) não é suportado.") }
            let key = ImportCrypto.pbkdf2SHA256(password: Data(password.utf8), salt: salt,
                                                iterations: Importers.int(object["iterations"], 310_000), length: 32)
            guard let plain = open(sealed, key: key) else { throw ImportError.wrongPassword }
            payload = plain
        } else if let data = object["data"] as? String, let decoded = Data(base64Encoded: data) {
            payload = decoded
        } else if let inner = object["data"] ?? object["accounts"] ?? object["items"],
                  let data = try? JSONSerialization.data(withJSONObject: inner) {
            payload = data
        } else {
            throw ImportError.unrecognized
        }
        return parse(payload)
    }

    static func open(_ sealed: Data, key: Data) -> Data? {
        let symmetric = SymmetricKey(data: key)
        if let box = try? AES.GCM.SealedBox(combined: sealed), let plain = try? AES.GCM.open(box, using: symmetric) { return plain }
        if let box = try? ChaChaPoly.SealedBox(combined: sealed), let plain = try? ChaChaPoly.open(box, using: symmetric) { return plain }
        return nil
    }

    /// Percorre o JSON decifrado: cada objeto com `secret` ou com um link otpauth:// vira uma conta.
    static func parse(_ data: Data) -> ImportResult {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return Importers.text(data, format: .sekura) }
        var accounts: [ImportedAccount] = []
        var skipped: [String] = []
        func first(_ entry: [String: Any], _ keys: [String]) -> String {
            for key in keys { let v = Importers.string(entry[key]); if !v.isEmpty { return v } }
            return ""
        }
        func visit(_ node: Any) {
            if let list = node as? [Any] { list.forEach(visit); return }
            guard let entry = node as? [String: Any] else { return }
            let issuer = first(entry, ["issuer", "service", "serviceName", "title", "site"])
            let name = first(entry, ["account", "accountName", "name", "label", "username", "user", "email"])
            let uri = entry.values.compactMap { $0 as? String }.first { $0.lowercased().hasPrefix("otpauth://") }
            let secret = first(entry, ["secret", "secretKey", "totpSecret", "seed", "key"])
            if uri != nil || !secret.isEmpty {
                let otp: OTPAccount?
                if let uri {
                    otp = Importers.totpField(uri, issuer: issuer, name: name)
                } else {
                    otp = Importers.account(issuer: issuer, name: name, secret: secret.replacingOccurrences(of: " ", with: ""),
                                            type: first(entry, ["type", "kind"]).isEmpty ? "totp" : first(entry, ["type", "kind"]),
                                            algorithm: Importers.algorithm(entry["algorithm"]),
                                            digits: Importers.int(entry["digits"], 6), period: Importers.int(entry["period"], 30),
                                            counter: Importers.int(entry["counter"], 0))
                }
                if let otp {
                    let pass = first(entry, ["password", "pass"])
                    let login = first(entry, ["email", "username", "login"])
                    accounts.append(ImportedAccount(otp: otp, email: login.isEmpty && name.contains("@") ? name : login,
                                                    password: pass.isEmpty ? nil : pass,
                                                    url: first(entry, ["url", "website", "domain"]), notes: first(entry, ["notes", "note"])))
                } else {
                    skipped.append("\(issuer.isEmpty ? name : issuer): segredo inválido")
                }
                return
            }
            entry.values.forEach(visit)
        }
        visit(root)
        return ImportResult(format: .sekura, accounts: accounts, skipped: skipped)
    }

    /// Só para testes: cifra como o Sekura (AES-GCM combined).
    static func encrypt(_ plain: Data, password: String, salt: Data, iterations: Int) throws -> Data {
        let key = ImportCrypto.pbkdf2SHA256(password: Data(password.utf8), salt: salt, iterations: iterations, length: 32)
        return try AES.GCM.seal(plain, using: SymmetricKey(data: key)).combined!
    }
}

// MARK: - Proton Authenticator

/// `{"version":1,"entries":[{"content":{"uri":"otpauth://…","name":"…"},"note":"…"}]}`.
/// O backup cifrado usa Argon2 (não está nos frameworks da Apple): pede para exportar sem senha.
enum Proton {
    static func read(_ object: [String: Any]) throws -> ImportResult {
        if object["entries"] == nil, object["salt"] != nil {
            throw ImportError.unsupported("Backup cifrado do Proton Authenticator (Argon2) não é suportado: exporte sem senha e importe esse arquivo.")
        }
        var accounts: [ImportedAccount] = []
        var skipped: [String] = []
        for entry in object["entries"] as? [[String: Any]] ?? [] {
            let content = entry["content"] as? [String: Any] ?? entry
            let uri = Importers.string(content["uri"])
            let label = Importers.string(content["name"])
            guard let otp = try? OTPAccount(uri: uri) else { skipped.append(label.isEmpty ? "entrada sem link válido" : "\(label): link inválido"); continue }
            accounts.append(ImportedAccount(otp: otp, notes: Importers.string(entry["note"])))
        }
        return ImportResult(format: .proton, accounts: accounts, skipped: skipped)
    }
}

// MARK: - 2FAS

/// `.2fas`: `services` em claro ou `servicesEncrypted` = "cifrado+tag:salt:iv" (Base64),
/// chave PBKDF2-HMAC-SHA256 com 10 000 iterações e AES-256-GCM.
enum TwoFAS {
    static func read(_ object: [String: Any], password: String?) throws -> ImportResult {
        var services = object["services"] as? [[String: Any]] ?? []
        if let encrypted = object["servicesEncrypted"] as? String, !encrypted.isEmpty {
            guard let password, !password.isEmpty else { throw ImportError.needsPassword(.twoFAS) }
            services = try decrypt(encrypted, password: password)
        }
        var accounts: [ImportedAccount] = []
        var skipped: [String] = []
        for service in services {
            let otp = service["otp"] as? [String: Any] ?? [:]
            let title = Importers.string(service["name"])
            let issuer = Importers.string(otp["issuer"]).isEmpty ? title : Importers.string(otp["issuer"])
            let name = Importers.string(otp["account"]).isEmpty ? Importers.string(otp["label"]) : Importers.string(otp["account"])
            let type = Importers.string(otp["tokenType"]).isEmpty ? "TOTP" : Importers.string(otp["tokenType"])
            guard ["TOTP", "HOTP", "STEAM"].contains(type.uppercased()) else { skipped.append("\(title): tipo \(type) não suportado"); continue }
            guard let account = Importers.account(issuer: issuer, name: name, secret: Importers.string(service["secret"]), type: type,
                                                  algorithm: Importers.algorithm(otp["algorithm"]), digits: Importers.int(otp["digits"], 6),
                                                  period: Importers.int(otp["period"], 30), counter: Importers.int(otp["counter"], 0)) else {
                skipped.append("\(title): segredo inválido"); continue
            }
            accounts.append(ImportedAccount(otp: account))
        }
        return ImportResult(format: .twoFAS, accounts: accounts, skipped: skipped)
    }

    static func decrypt(_ field: String, password: String) throws -> [[String: Any]] {
        let parts = field.split(separator: ":").map { Data(base64Encoded: String($0)) }
        guard parts.count >= 3, let sealed = parts[0], let salt = parts[1], let iv = parts[2], sealed.count > 16 else {
            throw ImportError.unsupported("Campo cifrado do 2FAS em formato desconhecido.")
        }
        let key = ImportCrypto.pbkdf2SHA256(password: Data(password.utf8), salt: salt, iterations: 10_000, length: 32)
        let plain: Data
        do {
            plain = try ImportCrypto.aesGCMOpen(key: key, nonce: iv, ciphertext: sealed.dropLast(16), tag: sealed.suffix(16))
        } catch {
            throw ImportError.wrongPassword
        }
        guard let services = try JSONSerialization.jsonObject(with: plain) as? [[String: Any]] else { throw ImportError.wrongPassword }
        return services
    }

    /// Cifra no formato do 2FAS (usado nos testes).
    static func encrypt(_ services: [[String: Any]], password: String, salt: Data, iv: Data) throws -> String {
        let key = ImportCrypto.pbkdf2SHA256(password: Data(password.utf8), salt: salt, iterations: 10_000, length: 32)
        let box = try AES.GCM.seal(try JSONSerialization.data(withJSONObject: services), using: SymmetricKey(data: key), nonce: AES.GCM.Nonce(data: iv))
        return [box.ciphertext + box.tag, salt, iv].map { $0.base64EncodedString() }.joined(separator: ":")
    }
}

// MARK: - Aegis

/// `{"header":{"slots":…,"params":…},"db":…}`. Em claro, `db` é o objeto; cifrado, `db` é Base64 e a
/// chave mestra vem de um slot de senha (scrypt + AES-GCM).
enum Aegis {
    static func read(_ object: [String: Any], password: String?) throws -> ImportResult {
        let db: [String: Any]
        if let plain = object["db"] as? [String: Any] {
            db = plain
        } else if let sealed = object["db"] as? String {
            guard let password, !password.isEmpty else { throw ImportError.needsPassword(.aegis) }
            db = try decrypt(sealed, header: object["header"] as? [String: Any] ?? [:], password: password)
        } else {
            throw ImportError.unrecognized
        }
        var accounts: [ImportedAccount] = []
        var skipped: [String] = []
        for entry in db["entries"] as? [[String: Any]] ?? [] {
            let type = Importers.string(entry["type"])
            let issuer = Importers.string(entry["issuer"])
            let name = Importers.string(entry["name"])
            let title = issuer.isEmpty ? name : issuer
            guard ["totp", "hotp", "steam"].contains(type) else { skipped.append("\(title): tipo \(type) não suportado"); continue }
            let info = entry["info"] as? [String: Any] ?? [:]
            guard let otp = Importers.account(issuer: issuer, name: name, secret: Importers.string(info["secret"]), type: type,
                                              algorithm: Importers.algorithm(info["algo"]), digits: Importers.int(info["digits"], 6),
                                              period: Importers.int(info["period"], 30), counter: Importers.int(info["counter"], 0)) else {
                skipped.append("\(title): segredo inválido"); continue
            }
            accounts.append(ImportedAccount(otp: otp, notes: Importers.string(entry["note"])))
        }
        return ImportResult(format: .aegis, accounts: accounts, skipped: skipped)
    }

    static func decrypt(_ sealed: String, header: [String: Any], password: String) throws -> [String: Any] {
        let slots = (header["slots"] as? [[String: Any]] ?? []).filter { Importers.int($0["type"], -1) == 1 }
        guard !slots.isEmpty else { throw ImportError.unsupported("O cofre do Aegis não tem slot de senha (só biometria). Exporte com senha.") }
        guard let params = header["params"] as? [String: Any],
              let nonce = Importers.hex(Importers.string(params["nonce"])), let tag = Importers.hex(Importers.string(params["tag"])),
              let ciphertext = Data(base64Encoded: sealed) else { throw ImportError.unrecognized }
        for slot in slots {
            guard let salt = Importers.hex(Importers.string(slot["salt"])), let encryptedKey = Importers.hex(Importers.string(slot["key"])),
                  let keyParams = slot["key_params"] as? [String: Any],
                  let keyNonce = Importers.hex(Importers.string(keyParams["nonce"])), let keyTag = Importers.hex(Importers.string(keyParams["tag"])) else { continue }
            let derived = try Scrypt.derive(password: Data(password.utf8), salt: salt, n: Importers.int(slot["n"], 32768),
                                            r: Importers.int(slot["r"], 8), p: Importers.int(slot["p"], 1), length: 32)
            guard let master = try? ImportCrypto.aesGCMOpen(key: derived, nonce: keyNonce, ciphertext: encryptedKey, tag: keyTag) else { continue }
            let plain = try ImportCrypto.aesGCMOpen(key: master, nonce: nonce, ciphertext: ciphertext, tag: tag)
            guard let db = try JSONSerialization.jsonObject(with: plain) as? [String: Any] else { throw ImportError.unrecognized }
            return db
        }
        throw ImportError.wrongPassword
    }
}

// MARK: - Bitwarden

/// Exportação `.json`: itens de login com `login.totp` (link, steam:// ou segredo), usuário, senha e URL.
/// “Protegida por senha” (PBKDF2) também; a cifrada pela conta e a com Argon2 não.
enum Bitwarden {
    static func read(_ object: [String: Any], password: String?) throws -> ImportResult {
        var root = object
        if (object["encrypted"] as? Bool) == true {
            guard (object["passwordProtected"] as? Bool) == true else {
                throw ImportError.unsupported("Exportação do Bitwarden cifrada pela conta não pode ser lida fora dele. Exporte em .json (ou .json protegido por senha).")
            }
            guard let password, !password.isEmpty else { throw ImportError.needsPassword(.bitwarden) }
            root = try decrypt(object, password: password)
        }
        var accounts: [ImportedAccount] = []
        var skipped: [String] = []
        for item in root["items"] as? [[String: Any]] ?? [] {
            guard let login = item["login"] as? [String: Any] else { continue }
            let totp = Importers.string(login["totp"])
            guard !totp.isEmpty else { continue }
            let title = Importers.string(item["name"])
            let username = Importers.string(login["username"])
            guard let otp = Importers.totpField(totp, issuer: title, name: username) else { skipped.append("\(title): TOTP inválido"); continue }
            let url = (login["uris"] as? [[String: Any]])?.lazy.map { Importers.string($0["uri"]) }.first { !$0.isEmpty } ?? ""
            let pass = Importers.string(login["password"])
            accounts.append(ImportedAccount(otp: otp, email: username, password: pass.isEmpty ? nil : pass, url: url,
                                            notes: Importers.string(item["notes"])))
        }
        return ImportResult(format: .bitwarden, accounts: accounts, skipped: skipped)
    }

    static func decrypt(_ object: [String: Any], password: String) throws -> [String: Any] {
        guard Importers.int(object["kdfType"], 0) == 0 else {
            throw ImportError.unsupported("Este .json do Bitwarden usa Argon2. Exporte de novo com a conta em PBKDF2, ou em .json sem senha.")
        }
        let salt = Data(Importers.string(object["salt"]).utf8)
        let key = ImportCrypto.pbkdf2SHA256(password: Data(password.utf8), salt: salt, iterations: Importers.int(object["kdfIterations"], 600_000), length: 32)
        let prk = SymmetricKey(data: key)
        let encKey = HKDF<SHA256>.expand(pseudoRandomKey: prk, info: Data("enc".utf8), outputByteCount: 32).withUnsafeBytes { Data($0) }
        let macKey = HKDF<SHA256>.expand(pseudoRandomKey: prk, info: Data("mac".utf8), outputByteCount: 32).withUnsafeBytes { Data($0) }
        let validation = Importers.string(object["encKeyValidation_DO_NOT_EDIT"])
        if !validation.isEmpty { _ = try open(validation, encKey: encKey, macKey: macKey) }
        let plain = try open(Importers.string(object["data"]), encKey: encKey, macKey: macKey)
        guard let root = try JSONSerialization.jsonObject(with: plain) as? [String: Any] else { throw ImportError.wrongPassword }
        return root
    }

    /// EncString tipo 2: "2.iv|dados|mac" (AES-256-CBC + HMAC-SHA256).
    static func open(_ encString: String, encKey: Data, macKey: Data) throws -> Data {
        guard encString.hasPrefix("2.") else { throw ImportError.unsupported("Formato de cifra do Bitwarden desconhecido.") }
        let parts = encString.dropFirst(2).split(separator: "|").map { Data(base64Encoded: String($0)) }
        guard parts.count == 3, let iv = parts[0], let data = parts[1], let mac = parts[2] else { throw ImportError.unrecognized }
        let expected = Data(HMAC<SHA256>.authenticationCode(for: iv + data, using: SymmetricKey(data: macKey)))
        guard expected == mac else { throw ImportError.wrongPassword }
        return try ImportCrypto.aesCBCDecrypt(key: encKey, iv: iv, ciphertext: data)
    }
}

// MARK: - 1Password

/// `.1pux` é um zip com `export.data` (JSON). Descompactado com `ditto` numa pasta temporária, apagada em seguida.
enum OnePassword {
    static func read(zip: Data) throws -> ImportResult {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("keyport-1pux-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = folder.appendingPathComponent("export.1pux")
        try zip.write(to: archive)
        let output = folder.appendingPathComponent("out", isDirectory: true)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", archive.path, output.path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let data = try? Data(contentsOf: output.appendingPathComponent("export.data")),
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ImportError.unsupported("Não consegui abrir o .1pux (precisa ter o arquivo export.data).")
        }
        return read(object)
    }

    static func read(_ object: [String: Any]) -> ImportResult {
        var accounts: [ImportedAccount] = []
        var skipped: [String] = []
        for account in object["accounts"] as? [[String: Any]] ?? [] {
            for vault in account["vaults"] as? [[String: Any]] ?? [] {
                for wrapper in vault["items"] as? [[String: Any]] ?? [] {
                    let item = wrapper["item"] as? [String: Any] ?? wrapper
                    if Importers.string(item["state"]) == "archived" { continue }
                    let overview = item["overview"] as? [String: Any] ?? [:]
                    let details = item["details"] as? [String: Any] ?? [:]
                    let title = Importers.string(overview["title"])
                    let fields = details["loginFields"] as? [[String: Any]] ?? []
                    let username = fields.first { Importers.string($0["designation"]) == "username" }.map { Importers.string($0["value"]) } ?? ""
                    let pass = fields.first { Importers.string($0["designation"]) == "password" }.map { Importers.string($0["value"]) } ?? ""
                    var totps: [String] = []
                    for section in details["sections"] as? [[String: Any]] ?? [] {
                        for field in section["fields"] as? [[String: Any]] ?? [] {
                            if let value = field["value"] as? [String: Any], let totp = value["totp"] as? String, !totp.isEmpty { totps.append(totp) }
                        }
                    }
                    for totp in totps {
                        guard let otp = Importers.totpField(totp, issuer: title, name: username) else { skipped.append("\(title): TOTP inválido"); continue }
                        accounts.append(ImportedAccount(otp: otp, email: username, password: pass.isEmpty ? nil : pass,
                                                        url: Importers.string(overview["url"]), notes: Importers.string(details["notesPlain"])))
                    }
                }
            }
        }
        return ImportResult(format: .onePassword, accounts: accounts, skipped: skipped)
    }
}
