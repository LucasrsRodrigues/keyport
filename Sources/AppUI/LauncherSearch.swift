import Foundation
import Vault

/// Busca do launcher (Figma 02 [2]): só contas de grupos com “Mostrar na barra de menu”, fora do arquivo.
/// Vazia: recentes + o resto (favoritos primeiro). Com texto: pontua serviço, conta, e-mail e grupo.
@MainActor
public enum LauncherSearch {
    public struct Section: Identifiable {
        public let title: String
        public let records: [AccountRecord]
        public var id: String { title }
    }

    public static func visible(_ records: [AccountRecord]) -> [AccountRecord] {
        records.filter { !$0.archived && ($0.group?.showInMenuBar ?? true) }
    }

    public static func sections(_ query: String, records: [AccountRecord], now: Date = .now, recentLimit: Int = 5) -> [Section] {
        let pool = visible(records)
        let terms = normalize(query).split(separator: " ").map(String.init)
        if terms.isEmpty {
            let recent = Array(pool.filter { $0.lastUsedAt != nil }
                .sorted { $0.lastUsedAt! > $1.lastUsedAt! }
                .prefix(recentLimit))
            let ids = Set(recent.map(\.id))
            let rest = Library.sorted(pool.filter { !ids.contains($0.id) })
            let favorites = rest.filter(\.isFavorite), others = rest.filter { !$0.isFavorite }
            return [Section(title: "RECENTES", records: recent),
                    Section(title: "FAVORITOS", records: favorites),
                    Section(title: "CONTAS", records: others)].filter { !$0.records.isEmpty }
        }
        var scored: [(record: AccountRecord, score: Int)] = []
        for record in pool {
            if let value = score(record, terms: terms, now: now) { scored.append((record, value)) }
        }
        scored.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            return a.record.title.localizedStandardCompare(b.record.title) == .orderedAscending
        }
        let ranked = scored.map(\.record)
        return ranked.isEmpty ? [] : [Section(title: "RESULTADOS", records: ranked)]
    }

    /// Todas as linhas na ordem em que aparecem (para ↑↓ e ⌘1–9).
    public static func flattened(_ sections: [Section]) -> [AccountRecord] { sections.flatMap(\.records) }

    static func normalize(_ text: String) -> String {
        text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
    }

    /// nil = não casa. Todos os termos precisam casar em algum campo.
    static func score(_ record: AccountRecord, terms: [String], now: Date) -> Int? {
        let issuer = normalize(record.issuer), name = normalize(record.name)
        let email = normalize(record.email), group = normalize(record.group?.name ?? "")
        var total = 0
        for term in terms {
            var best = 0
            if issuer == term { best = 100 }
            else if issuer.hasPrefix(term) { best = 80 }
            else if issuer.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: { $0.hasPrefix(term) }) { best = 60 }
            else if name.hasPrefix(term) || email.hasPrefix(term) { best = 45 }
            else if group.hasPrefix(term) { best = 35 }
            else if issuer.contains(term) || name.contains(term) || email.contains(term) { best = 20 }
            else if isSubsequence(term, of: issuer) { best = 8 }
            guard best > 0 else { return nil }
            total += best
        }
        if let used = record.lastUsedAt, now.timeIntervalSince(used) < 86_400 { total += 15 }
        if record.isFavorite { total += 10 }
        return total
    }

    static func isSubsequence(_ needle: String, of haystack: String) -> Bool {
        var it = haystack.makeIterator()
        return needle.allSatisfy { c in
            while let h = it.next() { if h == c { return true } }
            return false
        }
    }
}
