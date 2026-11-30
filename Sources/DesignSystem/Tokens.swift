import AppKit
import SwiftUI

// Tokens do Figma (Keyport, página 07 — coleções Color e Dimension).
// Regra (igual ao Shellport): o que tem equivalente no sistema usa o sistema (texto, separador,
// destaque), para acompanhar acessibilidade e a cor de destaque do usuário. O resto vem do Figma.

/// Cor com variante clara e escura, resolvida pelo `colorScheme` do ambiente.
public struct DSColor: ShapeStyle, Sendable {
    let light: Color
    let dark: Color

    init(_ light: UInt32, _ lightAlpha: Double = 1, dark: UInt32, _ darkAlpha: Double = 1) {
        self.light = Color(hex: light, alpha: lightAlpha)
        self.dark = Color(hex: dark, alpha: darkAlpha)
    }

    public func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        (environment.colorScheme == .dark ? dark : light).resolve(in: environment)
    }
}

extension Color {
    public init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

public enum DS {
    public enum Background {
        public static let window = DSColor(0xFFFFFF, dark: 0x1E1E1E)
        public static let sidebar = DSColor(0xF2F1F6, dark: 0x2A2A2C)
        public static let content = DSColor(0xFFFFFF, dark: 0x1E1E1E)
        public static let elevated = DSColor(0xFFFFFF, dark: 0x2C2C2E)
        public static let launcher = DSColor(0xF6F6F8, 0.95, dark: 0x262628, 0.95)
    }

    public enum Fill {
        public static let primary = DSColor(0x787880, 0.12, dark: 0x787880, 0.36)
        public static let secondary = DSColor(0x787880, 0.08, dark: 0x787880, 0.25)
        public static let selected = DSColor(0x0A84FF, 0.12, dark: 0x0A84FF, 0.20)
    }

    public enum Label {
        public static let primary = Color(nsColor: .labelColor)
        public static let secondary = Color(nsColor: .secondaryLabelColor)
        public static let tertiary = Color(nsColor: .tertiaryLabelColor)
    }

    public static let separator = Color(nsColor: .separatorColor)
    public static let accent = Color.accentColor
    public static let code = DSColor(0x1C1C1E, dark: 0xF2F2F7)

    public enum Timer {
        public static let ok = Color(hex: 0x30D158)
        public static let warn = Color(hex: 0xFF9F0A)
        public static let danger = Color(hex: 0xFF453A)
    }

    public enum Status {
        public static let warningSoft = DSColor(0xFF9F0A, 0.15, dark: 0xFF9F0A, 0.20)
        public static let dangerSoft = DSColor(0xFF453A, 0.12, dark: 0xFF453A, 0.20)
        public static let successSoft = DSColor(0x30D158, 0.14, dark: 0x30D158, 0.20)
    }

    public enum Space {
        public static let xs: CGFloat = 4
        public static let s: CGFloat = 8
        public static let m: CGFloat = 12
        public static let l: CGFloat = 16
        public static let xl: CGFloat = 24
    }

    public enum Radius {
        public static let s: CGFloat = 6
        public static let m: CGFloat = 8
        public static let l: CGFloat = 10
        public static let xl: CGFloat = 12
    }

    public enum Font {
        /// Código na lista (Figma Code/Row: 22 pt, SF Mono no app).
        public static let codeRow = SwiftUI.Font.system(size: 22, weight: .medium, design: .monospaced)
        /// Código grande do inspector (Code/Hero).
        public static let codeHero = SwiftUI.Font.system(size: 34, weight: .medium, design: .monospaced)
        public static let codeCompact = SwiftUI.Font.system(size: 15, weight: .medium, design: .monospaced)
        public static let codeSmall = SwiftUI.Font.system(size: 12, weight: .regular, design: .monospaced)
    }
}

/// Cores de grupo (Figma group/*). `rawValue` é o que fica salvo no banco.
public enum GroupColor: String, CaseIterable, Identifiable, Sendable {
    case blue, purple, green, orange, pink, gray

    public var id: String { rawValue }

    public var color: Color {
        switch self {
        case .blue: Color(hex: 0x0A84FF)
        case .purple: Color(hex: 0xBF5AF2)
        case .green: Color(hex: 0x30D158)
        case .orange: Color(hex: 0xFF9F0A)
        case .pink: Color(hex: 0xFF375F)
        case .gray: Color(hex: 0x8E8E93)
        }
    }

    public var displayName: String {
        switch self {
        case .blue: "Azul"
        case .purple: "Roxo"
        case .green: "Verde"
        case .orange: "Laranja"
        case .pink: "Rosa"
        case .gray: "Cinza"
        }
    }

    public static func named(_ raw: String) -> GroupColor { GroupColor(rawValue: raw) ?? .blue }
}

/// Ícones oferecidos para grupos (Figma 04: folder, building, person, briefcase, globe, key, shield, star).
public enum GroupIcon {
    public static let all = ["folder", "building.2", "person", "briefcase", "globe", "key", "shield", "star",
                             "flask", "graduationcap", "house", "cart"]
}
