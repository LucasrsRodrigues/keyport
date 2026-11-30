import Foundation
import Testing
@testable import OTPKit

@Test func base32RoundTrip() {
    #expect(Base32.decode("JBSWY3DPEHPK3PXP") == Data("Hello!".utf8) + Data([0xDE, 0xAD, 0xBE, 0xEF]))
    #expect(Base32.decode("jbsw y3dp-ehpk 3pxp====") == Base32.decode("JBSWY3DPEHPK3PXP"))
    #expect(Base32.decode("JBSW1") == nil) // "1" não existe no alfabeto
    for length in 0..<40 {
        let data = Data((0..<length).map { UInt8(truncatingIfNeeded: $0 &* 37 &+ 11) })
        #expect(Base32.decode(Base32.encode(data)) == data)
    }
}

@Test func parseGoogleExampleURI() throws {
    let account = try OTPAccount(uri: "otpauth://totp/Example:alice@google.com?secret=JBSWY3DPEHPK3PXP&issuer=Example")
    #expect(account.issuer == "Example")
    #expect(account.name == "alice@google.com")
    #expect(account.algorithm == .sha1)
    #expect(account.digits == 6)
    #expect(account.kind == .totp(period: 30))
}

@Test func parseFullURI() throws {
    let account = try OTPAccount(uri: "otpauth://totp/ACME%20Co:john.doe@email.com?secret=HXDMVJECJJWSRB3HWIZR4IFUGFTMXBOZ&issuer=ACME%20Co&algorithm=SHA256&digits=8&period=60")
    #expect(account.issuer == "ACME Co")
    #expect(account.name == "john.doe@email.com")
    #expect(account.algorithm == .sha256)
    #expect(account.digits == 8)
    #expect(account.kind == .totp(period: 60))
}

@Test func parseVariants() throws {
    // Sem emissor no rótulo, emissor só no parâmetro.
    let a = try OTPAccount(uri: "otpauth://totp/lucas@empresa.com?secret=JBSWY3DPEHPK3PXP&issuer=GitHub")
    #expect(a.issuer == "GitHub" && a.name == "lucas@empresa.com")
    // HOTP.
    let h = try OTPAccount(uri: "otpauth://hotp/Svc:me?secret=JBSWY3DPEHPK3PXP&counter=42")
    #expect(h.kind == .hotp(counter: 42))
    // Steam (formato usado por 2FAS/Aegis).
    let s = try OTPAccount(uri: "otpauth://totp/Steam:lucasrs?secret=JBSWY3DPEHPK3PXP&issuer=Steam&encoder=steam")
    #expect(s.kind == .steam && s.digits == 5)
    // Esquema e tipo em maiúsculas.
    #expect((try? OTPAccount(uri: "OTPAUTH://TOTP/X?secret=JBSWY3DPEHPK3PXP")) != nil)
}

@Test func parseErrors() {
    #expect(throws: OTPAuthURIError.notOTPAuth) { try OTPAccount(uri: "https://example.com") }
    #expect(throws: OTPAuthURIError.missingSecret) { try OTPAccount(uri: "otpauth://totp/X") }
    #expect(throws: OTPAuthURIError.invalidSecret) { try OTPAccount(uri: "otpauth://totp/X?secret=0189") }
    #expect(throws: OTPAuthURIError.invalidParameter("algorithm")) { try OTPAccount(uri: "otpauth://totp/X?secret=JBSWY3DPEHPK3PXP&algorithm=MD5") }
    #expect(throws: OTPAuthURIError.invalidParameter("counter")) { try OTPAccount(uri: "otpauth://hotp/X?secret=JBSWY3DPEHPK3PXP") }
    #expect(throws: OTPAuthURIError.unsupportedType("motp")) { try OTPAccount(uri: "otpauth://motp/X?secret=JBSWY3DPEHPK3PXP") }
}

@Test func uriRoundTrip() throws {
    let accounts = [
        OTPAccount(issuer: "GitHub", name: "lucas@empresa.com", secret: Base32.decode("JBSWY3DPEHPK3PXP")!),
        OTPAccount(issuer: "AWS", name: "root · conta 4821", secret: Data((0..<20).map { UInt8($0) }), algorithm: .sha512, digits: 8, kind: .totp(period: 60)),
        OTPAccount(name: "sem emissor", secret: Data([9, 8, 7]), kind: .hotp(counter: 7)),
        OTPAccount(issuer: "Steam", name: "lucasrs", secret: Data([1, 2, 3, 4]), kind: .steam),
    ]
    for account in accounts {
        #expect(try OTPAccount(uri: account.uri) == account)
    }
}

@Test func migrationRoundTrip() throws {
    let accounts = [
        OTPAccount(issuer: "GitHub", name: "lucasrs", secret: Base32.decode("JBSWY3DPEHPK3PXP")!),
        OTPAccount(issuer: "Nubank", name: "CPF 123", secret: Data((0..<20).map { UInt8($0 * 3) }), algorithm: .sha256, digits: 8),
        OTPAccount(name: "Servidor", secret: Data([0xFF, 0x00, 0x10]), kind: .hotp(counter: 300)),
    ]
    let uri = GoogleMigration.encode(accounts, batchSize: 2, batchIndex: 1, batchID: -123456)
    #expect(uri.hasPrefix("otpauth-migration://offline?data="))
    let batch = try GoogleMigration.decode(uri: uri)
    #expect(batch.accounts == accounts)
    #expect(batch.skipped.isEmpty)
    #expect(batch.batchSize == 2 && batch.batchIndex == 1 && batch.batchID == -123456)
}

@Test func migrationNameWithIssuerPrefixAndMD5() throws {
    var p = ProtobufWriter()
    p.bytes(1, Data([1, 2, 3, 4, 5]))
    p.bytes(2, Data("Dropbox:lucas@gmail.com".utf8))
    p.varint(4, 1); p.varint(5, 1); p.varint(6, 2)
    var md5 = ProtobufWriter()
    md5.bytes(1, Data([1, 2, 3]))
    md5.bytes(2, Data("Velho".utf8))
    md5.varint(4, 4)
    var payload = ProtobufWriter()
    payload.bytes(1, p.data)
    payload.bytes(1, md5.data)
    payload.varint(99, 5) // campo desconhecido: deve ser ignorado
    let batch = try GoogleMigration.decode(payload: payload.data)
    #expect(batch.accounts.count == 1)
    #expect(batch.accounts[0].issuer == "Dropbox" && batch.accounts[0].name == "lucas@gmail.com")
    #expect(batch.skipped == ["Velho: algoritmo MD5 não suportado"])
}

@Test func migrationMalformed() {
    #expect(throws: GoogleMigrationError.notMigrationURI) { try GoogleMigration.decode(uri: "otpauth://totp/x?secret=A") }
    #expect(throws: GoogleMigrationError.malformedPayload) { try GoogleMigration.decode(payload: Data([0x0A, 0x50, 0x01])) }
}
