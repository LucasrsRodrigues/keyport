import Foundation

/// Base32 (RFC 4648), o formato dos segredos em `otpauth://`.
/// A leitura é tolerante: ignora maiúsculas/minúsculas, espaços, hífens e o padding `=`.
public enum Base32 {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)
    private static let lookup: [UInt8: UInt8] = {
        var table: [UInt8: UInt8] = [:]
        for (index, char) in alphabet.enumerated() { table[char] = UInt8(index) }
        return table
    }()

    /// Devolve `nil` se houver algum caractere fora do alfabeto.
    public static func decode(_ string: String) -> Data? {
        var output = Data()
        var buffer: UInt32 = 0
        var bits = 0
        for char in string.uppercased().utf8 {
            if char == UInt8(ascii: " ") || char == UInt8(ascii: "-") || char == UInt8(ascii: "=") { continue }
            guard let value = lookup[char] else { return nil }
            buffer = (buffer << 5) | UInt32(value)
            bits += 5
            if bits >= 8 {
                bits -= 8
                output.append(UInt8((buffer >> UInt32(bits)) & 0xFF))
            }
        }
        return output
    }

    /// Sem padding, como os apps autenticadores esperam no `otpauth://`.
    public static func encode(_ data: Data) -> String {
        var output = [UInt8]()
        var buffer: UInt32 = 0
        var bits = 0
        for byte in data {
            buffer = (buffer << 8) | UInt32(byte)
            bits += 8
            while bits >= 5 {
                bits -= 5
                output.append(alphabet[Int((buffer >> UInt32(bits)) & 0x1F)])
            }
        }
        if bits > 0 {
            output.append(alphabet[Int((buffer << UInt32(5 - bits)) & 0x1F)])
        }
        return String(decoding: output, as: UTF8.self)
    }
}
