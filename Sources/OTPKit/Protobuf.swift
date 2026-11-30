import Foundation

/// Leitor/escritor mínimo de protobuf (só o necessário para a migração do Google), sem dependências.
enum WireType: UInt64 {
    case varint = 0
    case fixed64 = 1
    case lengthDelimited = 2
    case fixed32 = 5
}

struct ProtobufReader {
    private let buffer: [UInt8]
    private var index = 0

    init(_ data: Data) { buffer = Array(data) }

    mutating func nextTag() throws -> (Int, WireType)? {
        guard index < buffer.count else { return nil }
        let key = try varint()
        guard let wire = WireType(rawValue: key & 0x7), key >> 3 > 0 else { throw GoogleMigrationError.malformedPayload }
        return (Int(key >> 3), wire)
    }

    mutating func varint() throws -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while true {
            guard index < buffer.count, shift < 64 else { throw GoogleMigrationError.malformedPayload }
            let byte = buffer[index]
            index += 1
            result |= UInt64(byte & 0x7F) << shift
            if byte & 0x80 == 0 { return result }
            shift += 7
        }
    }

    mutating func bytes() throws -> Data {
        let length = Int(try varint())
        guard length >= 0, index + length <= buffer.count else { throw GoogleMigrationError.malformedPayload }
        defer { index += length }
        return Data(buffer[index..<index + length])
    }

    mutating func skip(_ wire: WireType) throws {
        switch wire {
        case .varint: _ = try varint()
        case .lengthDelimited: _ = try bytes()
        case .fixed64: try advance(8)
        case .fixed32: try advance(4)
        }
    }

    private mutating func advance(_ count: Int) throws {
        guard index + count <= buffer.count else { throw GoogleMigrationError.malformedPayload }
        index += count
    }
}

struct ProtobufWriter {
    private(set) var data = Data()

    private mutating func raw(_ value: UInt64) {
        var value = value
        while value >= 0x80 {
            data.append(UInt8(value & 0x7F) | 0x80)
            value >>= 7
        }
        data.append(UInt8(value))
    }

    mutating func varint(_ field: Int, _ value: UInt64) {
        raw(UInt64(field) << 3 | WireType.varint.rawValue)
        raw(value)
    }

    mutating func bytes(_ field: Int, _ value: Data) {
        raw(UInt64(field) << 3 | WireType.lengthDelimited.rawValue)
        raw(UInt64(value.count))
        data.append(value)
    }
}
