import Foundation
import Testing
@testable import OTPKit

/// RFC 4226, Apêndice D: segredo ASCII "12345678901234567890", contadores 0…9.
@Test(arguments: Array(zip(UInt64(0)...9, [
    "755224", "287082", "359152", "969429", "338314",
    "254676", "287922", "162583", "399871", "520489",
])))
func rfc4226HOTP(counter: UInt64, expected: String) {
    let secret = Data("12345678901234567890".utf8)
    #expect(OTP.hotp(secret: secret, counter: counter) == expected)
}

/// RFC 4226, Apêndice D: valores truncados (antes do módulo).
@Test func rfc4226TruncatedValues() {
    let secret = Data("12345678901234567890".utf8)
    let expected: [UInt32] = [1284755224, 1094287082, 137359152, 1726969429, 1640338314,
                              868254676, 1918287922, 82162583, 673399871, 645520489]
    for (counter, value) in expected.enumerated() {
        #expect(OTP.truncatedValue(secret: secret, counter: UInt64(counter), algorithm: .sha1) == value)
    }
}

struct TOTPVector: Sendable, CustomTestStringConvertible {
    let time: TimeInterval
    let algorithm: OTPAlgorithm
    let code: String
    var testDescription: String { "\(algorithm.rawValue) T=\(Int(time))" }
}

private let seeds: [OTPAlgorithm: String] = [
    .sha1: "12345678901234567890",
    .sha256: "12345678901234567890123456789012",
    .sha512: "1234567890123456789012345678901234567890123456789012345678901234",
]

/// RFC 6238, Apêndice B: 8 dígitos, período de 30s.
private let rfc6238: [TOTPVector] = [
    (59, "94287082", "46119246", "90693936"),
    (1111111109, "07081804", "68084774", "25091201"),
    (1111111111, "14050471", "67062674", "99943326"),
    (1234567890, "89005924", "91819424", "93441116"),
    (2000000000, "69279037", "90698825", "38618901"),
    (20000000000, "65353130", "77737706", "47863826"),
].flatMap { row in
    [TOTPVector(time: row.0, algorithm: .sha1, code: row.1),
     TOTPVector(time: row.0, algorithm: .sha256, code: row.2),
     TOTPVector(time: row.0, algorithm: .sha512, code: row.3)]
}

@Test(arguments: rfc6238)
func rfc6238TOTP(vector: TOTPVector) {
    let account = OTPAccount(name: "rfc", secret: Data(seeds[vector.algorithm]!.utf8),
                             algorithm: vector.algorithm, digits: 8, kind: .totp(period: 30))
    #expect(account.code(at: Date(timeIntervalSince1970: vector.time)) == vector.code)
}

@Test func timeHelpers() {
    let account = OTPAccount(name: "a", secret: Data("12345678901234567890".utf8), digits: 8)
    let t = Date(timeIntervalSince1970: 59)
    #expect(account.secondsRemaining(at: t) == 1)
    // O "próximo" em T=59 é o código de T=60…89 (contador 2).
    #expect(account.nextCode(at: t) == OTP.hotp(secret: account.secret, counter: 2, digits: 8))
    #expect(OTPAccount(name: "h", secret: Data([1]), kind: .hotp(counter: 0)).nextCode() == nil)
}

@Test func steamFormat() {
    let account = OTPAccount(name: "s", secret: Data("12345678901234567890".utf8), kind: .steam)
    let code = account.code(at: Date(timeIntervalSince1970: 1_700_000_000))
    #expect(code.count == 5)
    #expect(code.allSatisfy { "23456789BCDFGHJKMNPQRTVWXY".contains($0) })
    #expect(account.digits == 5)
}
