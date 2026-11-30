import Foundation

/// Um código de recuperação (backup code) do site. Guardados juntos, em JSON, num item do Keychain.
public struct RecoveryCode: Codable, Equatable, Sendable, Identifiable {
    public var code: String
    public var usedAt: Date?
    public var id: String { code }

    public init(code: String, usedAt: Date? = nil) {
        self.code = code
        self.usedAt = usedAt
    }

    public var isUsed: Bool { usedAt != nil }

    /// Separa os códigos colados do site: um por linha, por espaço, vírgula ou ponto e vírgula.
    /// Ignora numeração ("1." / "1)"), duplicados e textos curtos demais para serem códigos.
    public static func parse(_ text: String) -> [RecoveryCode] {
        var seen = Set<String>()
        return text
            .components(separatedBy: CharacterSet(charactersIn: ",;\n\r\t "))
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " .)•*")) }
            .filter { token in token.count >= 4 && token.contains(where: \.isNumber) }
            .filter { seen.insert($0.lowercased()).inserted }
            .map { RecoveryCode(code: $0) }
    }
}

/// Filtro da busca (⌘F): serviço, conta, e-mail, URL e notas — nunca segredos.
public enum AccountSearch {
    public static func matches(_ record: AccountRecord, query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return true }
        let fields = [record.issuer, record.name, record.email, record.url, record.notes, record.group?.name ?? ""]
        return q.split(separator: " ").allSatisfy { term in
            fields.contains { $0.localizedStandardContains(term) }
        }
    }
}
