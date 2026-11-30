import SwiftUI

/// Cores de marca dos serviços mais comuns, embutidas no app (nada é buscado na internet).
/// O ícone do serviço é o monograma nessa cor; sem correspondência, usa a cor do grupo.
/// Os glifos das marcas (Simple Icons, CC0) entram quando o pacote for adicionado ao projeto.
public enum IssuerCatalog {
    /// Chave = nome normalizado (minúsculas, sem espaços nem pontuação).
    static let colors: [String: UInt32] = [
        "github": 0x24292F, "gitlab": 0xFC6D26, "bitbucket": 0x0052CC, "atlassian": 0x0052CC, "jira": 0x0052CC,
        "google": 0x4285F4, "googleworkspace": 0x4285F4, "gmail": 0xEA4335, "youtube": 0xFF0000,
        "microsoft": 0x00A4EF, "outlook": 0x0078D4, "azure": 0x0078D4, "office365": 0xD83B01,
        "aws": 0xFF9900, "amazonwebservices": 0xFF9900, "amazon": 0xFF9900,
        "apple": 0x000000, "icloud": 0x3693F3,
        "facebook": 0x0866FF, "meta": 0x0866FF, "instagram": 0xE4405F, "whatsapp": 0x25D366,
        "twitter": 0x000000, "x": 0x000000, "linkedin": 0x0A66C2, "reddit": 0xFF4500, "tiktok": 0x000000,
        "slack": 0x4A154B, "discord": 0x5865F2, "zoom": 0x0B5CFF, "notion": 0x000000, "figma": 0xF24E1E,
        "dropbox": 0x0061FF, "box": 0x0061D5,
        "cloudflare": 0xF38020, "digitalocean": 0x0080FF, "heroku": 0x430098, "vercel": 0x000000,
        "netlify": 0x00C7B7, "docker": 0x2496ED, "dockerhub": 0x2496ED, "npm": 0xCB3837, "pypi": 0x3775A9,
        "sentry": 0x362D59, "datadog": 0x632CA6, "okta": 0x007DC1, "auth0": 0xEB5424,
        "1password": 0x1A8CFF, "bitwarden": 0x175DDC, "proton": 0x6D4AFF, "protonmail": 0x6D4AFF, "lastpass": 0xD32D27,
        "stripe": 0x635BFF, "paypal": 0x003087, "shopify": 0x7AB55C,
        "nubank": 0x820AD1, "itau": 0xEC7000, "bradesco": 0xCC092F, "inter": 0xFF7A00, "c6bank": 0x242424,
        "binance": 0xF0B90B, "coinbase": 0x0052FF, "kraken": 0x5741D9,
        "steam": 0x1B2838, "epicgames": 0x313131, "twitch": 0x9146FF, "playstation": 0x0070D1, "xbox": 0x107C10,
        "salesforce": 0x00A1E0, "hubspot": 0xFF7A59, "adobe": 0xFF0000, "godaddy": 0x1BDBDB,
        "namecheap": 0xDE3723, "hostinger": 0x673DE6, "registrobr": 0x1D6FB8, "vercelapp": 0x000000,
    ]

    static func normalize(_ issuer: String) -> String {
        issuer.lowercased().folding(options: .diacriticInsensitive, locale: nil).filter { $0.isLetter || $0.isNumber }
    }

    /// Cor de marca do emissor, se conhecida. "Google Workspace" casa com "googleworkspace" antes de "google".
    public static func color(for issuer: String) -> Color? {
        let key = normalize(issuer)
        guard !key.isEmpty else { return nil }
        if let hex = colors[key] { return Color(hex: hex) }
        // Prefixo mais longo: "github enterprise" → github, "aws console" → aws.
        if let match = colors.keys.filter({ $0.count >= 3 && key.hasPrefix($0) }).max(by: { $0.count < $1.count }) {
            return Color(hex: colors[match]!)
        }
        return nil
    }
}
