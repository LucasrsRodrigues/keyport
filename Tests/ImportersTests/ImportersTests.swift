import CommonCrypto
import CryptoKit
import Foundation
import OTPKit
import Testing
@testable import Importers

private let secret = "JBSWY3DPEHPK3PXP"

private func json(_ object: Any) throws -> Data { try JSONSerialization.data(withJSONObject: object) }
private func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }

// MARK: scrypt (RFC 7914, seção 12)

@Test func scryptRFCVectors() throws {
    let v1 = try Scrypt.derive(password: Data(), salt: Data(), n: 16, r: 1, p: 1, length: 64)
    #expect(hex(v1) == "77d6576238657b203b19ca42c18a0497f16b4844e3074ae8dfdffa3fede21442fcd0069ded0948f8326a753a0fc81f17e8d3e0fb2e0d3628cf35e20c38d18906")
    let v2 = try Scrypt.derive(password: Data("password".utf8), salt: Data("NaCl".utf8), n: 1024, r: 8, p: 16, length: 64)
    #expect(hex(v2) == "fdbabe1c9d3472007856e7190d01e9fe7c6ad7cbc8237830e77376634b3731622eaf30d92e22a3886ff109279d9830dac727afb94a83ee6d8360cbdfa2cc0640")
}

// MARK: 2FAS

private var twoFASServices: [[String: Any]] { [
    ["name": "GitHub", "secret": secret, "otp": ["account": "lucas", "issuer": "GitHub", "digits": 6, "period": 30, "algorithm": "SHA1", "tokenType": "TOTP"]],
    ["name": "Steam", "secret": secret, "otp": ["account": "gamer", "tokenType": "STEAM"]],
    ["name": "Banco", "secret": secret, "otp": ["tokenType": "YANDEX"]],
] }

@Test func twoFASPlain() throws {
    let result = try Importers.read(json(["schemaVersion": 4, "services": twoFASServices]))
    #expect(result.format == .twoFAS)
    #expect(result.accounts.map(\.otp.issuer) == ["GitHub", "Steam"])
    #expect(result.accounts[1].otp.kind == .steam)
    #expect(result.skipped.count == 1)
}

@Test func twoFASEncrypted() throws {
    let field = try TwoFAS.encrypt(twoFASServices, password: "senha-forte", salt: Data(repeating: 7, count: 256), iv: Data(repeating: 9, count: 12))
    let file = try json(["schemaVersion": 4, "services": [], "servicesEncrypted": field])
    #expect(throws: ImportError.needsPassword(.twoFAS)) { try Importers.read(file) }
    #expect(throws: ImportError.wrongPassword) { try Importers.read(file, password: "errada") }
    #expect(try Importers.read(file, password: "senha-forte").accounts.count == 2)
}

// MARK: Aegis

private var aegisDB: [String: Any] { ["version": 3, "groups": [], "entries": [
    ["type": "totp", "name": "lucas", "issuer": "GitHub", "note": "trabalho", "info": ["secret": secret, "algo": "SHA256", "digits": 8, "period": 60]],
    ["type": "hotp", "name": "qa", "issuer": "Acme", "info": ["secret": secret, "algo": "SHA1", "digits": 6, "counter": 5]],
    ["type": "motp", "name": "x", "issuer": "Velho", "info": ["secret": "abc", "pin": "1234"]],
]] }

@Test func aegisPlain() throws {
    let result = try Importers.read(json(["version": 1, "header": ["slots": NSNull(), "params": NSNull()], "db": aegisDB]))
    #expect(result.format == .aegis)
    #expect(result.accounts[0].otp.algorithm == .sha256 && result.accounts[0].otp.digits == 8 && result.accounts[0].otp.kind == .totp(period: 60))
    #expect(result.accounts[0].notes == "trabalho")
    #expect(result.accounts[1].otp.kind == .hotp(counter: 5))
    #expect(result.skipped == ["Velho: tipo motp não suportado"])
}

@Test func aegisEncrypted() throws {
    let master = SymmetricKey(size: .bits256)
    let salt = Data(repeating: 3, count: 32)
    let derived = try Scrypt.derive(password: Data("aegis-pass".utf8), salt: salt, n: 1024, r: 8, p: 1, length: 32)
    let masterBytes = master.withUnsafeBytes { Data($0) }
    let keyBox = try AES.GCM.seal(masterBytes, using: SymmetricKey(data: derived))
    let dbBox = try AES.GCM.seal(json(aegisDB), using: master)
    let file = try json([
        "version": 1,
        "header": [
            "slots": [["type": 1, "uuid": UUID().uuidString, "key": hex(keyBox.ciphertext),
                       "key_params": ["nonce": hex(Data(keyBox.nonce)), "tag": hex(keyBox.tag)],
                       "n": 1024, "r": 8, "p": 1, "salt": hex(salt)]],
            "params": ["nonce": hex(Data(dbBox.nonce)), "tag": hex(dbBox.tag)],
        ],
        "db": dbBox.ciphertext.base64EncodedString(),
    ])
    #expect(throws: ImportError.needsPassword(.aegis)) { try Importers.read(file) }
    #expect(throws: ImportError.wrongPassword) { try Importers.read(file, password: "nope") }
    #expect(try Importers.read(file, password: "aegis-pass").accounts.count == 2)
}

// MARK: Proton e Ente

@Test func protonAndEnte() throws {
    let uri = "otpauth://totp/GitHub:lucas?secret=\(secret)&issuer=GitHub"
    let proton = try Importers.read(json(["version": 1, "entries": [["id": "1", "content": ["uri": uri, "entry_type": "Totp", "name": "GitHub"], "note": "pessoal"]]]))
    #expect(proton.format == .proton && proton.accounts.first?.notes == "pessoal")
    #expect(throws: ImportError.self) { try Importers.read(json(["version": 1, "salt": "abc", "content": "xyz"])) }

    let ente = try Importers.read(Data("\(uri)\notpauth://totp/AWS:root?secret=\(secret)&issuer=AWS&codeDisplay=%7B%7D\n".utf8))
    #expect(ente.format == .ente && ente.accounts.map(\.otp.issuer) == ["GitHub", "AWS"])
    #expect(throws: ImportError.empty) { try Importers.read(Data("nada aqui".utf8)) }
}

// MARK: Bitwarden

private var bitwardenItems: [String: Any] { ["encrypted": false, "items": [
    ["type": 1, "name": "GitHub", "notes": "conta do cliente", "login": ["username": "qa@cliente.com", "password": "s3nh@", "totp": "otpauth://totp/GitHub:qa?secret=\(secret)",
                                                                        "uris": [["uri": "https://github.com/login"]]]],
    ["type": 1, "name": "Steam", "login": ["username": "gamer", "totp": "steam://\(secret)"]],
    ["type": 1, "name": "Legado", "login": ["username": "root", "totp": "JBSW Y3DP EHPK 3PXP"]],
    ["type": 1, "name": "Sem MFA", "login": ["username": "x", "password": "y"]],
    ["type": 2, "name": "Nota segura"],
]] }

@Test func bitwardenPlain() throws {
    let result = try Importers.read(json(bitwardenItems))
    #expect(result.format == .bitwarden)
    #expect(result.accounts.count == 3)
    let github = result.accounts[0]
    #expect(github.email == "qa@cliente.com" && github.password == "s3nh@" && github.url == "https://github.com/login" && github.notes == "conta do cliente")
    #expect(result.accounts[1].otp.kind == .steam && result.accounts[1].otp.issuer == "Steam")
    #expect(result.accounts[2].otp.issuer == "Legado" && result.accounts[2].otp.name == "root")
}

private func cbcEncrypt(_ data: Data, key: Data, iv: Data) -> Data {
    var out = Data(count: data.count + 16)
    var moved = 0
    let outCount = out.count
    _ = out.withUnsafeMutableBytes { o in
        data.withUnsafeBytes { i in key.withUnsafeBytes { k in iv.withUnsafeBytes { v in
            CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                    k.baseAddress, key.count, v.baseAddress, i.baseAddress, data.count, o.baseAddress, outCount, &moved)
        } } }
    }
    return out.prefix(moved)
}

@Test func bitwardenPasswordProtected() throws {
    let salt = "c2FsdC1kby1iaXR3YXJkZW4="
    let key = ImportCrypto.pbkdf2SHA256(password: Data("bw-pass".utf8), salt: Data(salt.utf8), iterations: 1000, length: 32)
    let prk = SymmetricKey(data: key)
    let enc = HKDF<SHA256>.expand(pseudoRandomKey: prk, info: Data("enc".utf8), outputByteCount: 32).withUnsafeBytes { Data($0) }
    let mac = HKDF<SHA256>.expand(pseudoRandomKey: prk, info: Data("mac".utf8), outputByteCount: 32).withUnsafeBytes { Data($0) }
    func encString(_ plain: Data) -> String {
        let iv = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
        let ct = cbcEncrypt(plain, key: enc, iv: iv)
        let tag = Data(HMAC<SHA256>.authenticationCode(for: iv + ct, using: SymmetricKey(data: mac)))
        return "2." + [iv, ct, tag].map { $0.base64EncodedString() }.joined(separator: "|")
    }
    let file = try json(["encrypted": true, "passwordProtected": true, "salt": salt, "kdfType": 0, "kdfIterations": 1000,
                         "encKeyValidation_DO_NOT_EDIT": encString(Data(UUID().uuidString.utf8)), "data": encString(json(bitwardenItems))])
    #expect(throws: ImportError.needsPassword(.bitwarden)) { try Importers.read(file) }
    #expect(throws: ImportError.wrongPassword) { try Importers.read(file, password: "errada") }
    #expect(try Importers.read(file, password: "bw-pass").accounts.count == 3)
    #expect(throws: ImportError.self) { try Importers.read(json(["encrypted": true, "passwordProtected": false, "items": []])) }
}

// MARK: 1Password

@Test func onePasswordZip() throws {
    let export: [String: Any] = ["accounts": [["attrs": ["name": "Pessoal"], "vaults": [["attrs": ["name": "Private"], "items": [
        ["item": ["state": "active", "overview": ["title": "AWS", "url": "https://aws.amazon.com"],
                  "details": ["loginFields": [["designation": "username", "value": "root@empresa.com"], ["designation": "password", "value": "pw"]],
                              "notesPlain": "conta raiz",
                              "sections": [["fields": [["title": "one-time password", "value": ["totp": secret]]]]]]]],
        ["item": ["state": "active", "overview": ["title": "Só senha"], "details": ["loginFields": [["designation": "password", "value": "x"]]]]],
    ]]]]]]
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("1pux-test-\(UUID().uuidString)")
    let content = folder.appendingPathComponent("content")
    try FileManager.default.createDirectory(at: content, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try json(export).write(to: content.appendingPathComponent("export.data"))
    let zip = folder.appendingPathComponent("test.1pux")
    let ditto = Process()
    ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    ditto.arguments = ["-c", "-k", content.path, zip.path]
    try ditto.run()
    ditto.waitUntilExit()

    let result = try Importers.read(Data(contentsOf: zip))
    #expect(result.format == .onePassword)
    #expect(result.accounts.count == 1)
    let aws = try #require(result.accounts.first)
    #expect(aws.otp.issuer == "AWS" && aws.email == "root@empresa.com" && aws.password == "pw" && aws.url == "https://aws.amazon.com" && aws.notes == "conta raiz")
}

// MARK: Sekura

@Test func sekuraEncryptedBackup() throws {
    let inner: [String: Any] = ["accounts": [
        ["issuer": "AWS", "account": "root@empresa.com", "secret": secret, "digits": 6, "period": 30, "password": "pw"],
        ["uri": "otpauth://totp/GitHub:lucas?secret=\(secret)&issuer=GitHub"],
    ]]
    let salt = Data((0..<16).map { UInt8($0) })
    let sealed = try Sekura.encrypt(try json(inner), password: "senha", salt: salt, iterations: 1000)
    let file: [String: Any] = ["app": "sekura", "version": 1, "encrypted": true, "kdf": "pbkdf2-sha256",
                               "iterations": 1000, "salt": salt.base64EncodedString(), "data": sealed.base64EncodedString()]
    #expect(throws: ImportError.needsPassword(.sekura)) { try Importers.read(try json(file)) }
    #expect(throws: ImportError.wrongPassword) { try Importers.read(try json(file), password: "errada") }
    let result = try Importers.read(try json(file), password: "senha")
    #expect(result.format == .sekura)
    #expect(result.accounts.count == 2)
    let aws = try #require(result.accounts.first { $0.otp.issuer == "AWS" })
    #expect(aws.email == "root@empresa.com" && aws.password == "pw")
    #expect(result.accounts.contains { $0.otp.issuer == "GitHub" && $0.otp.name == "lucas" })
}
