import SwiftUI

/// Estado do anel conforme os segundos restantes (Figma Timer Ring: OK > 10 s, Warn ≤ 10 s, Danger ≤ 5 s).
public enum TimerState: Sendable, Equatable {
    case ok, warn, danger

    public init(remaining: Int) {
        self = remaining <= 5 ? .danger : remaining <= 10 ? .warn : .ok
    }

    public var color: Color {
        switch self {
        case .ok: DS.Timer.ok
        case .warn: DS.Timer.warn
        case .danger: DS.Timer.danger
        }
    }
}

/// Anel de tempo do TOTP. `fraction` = parte do período que ainda resta (0…1).
public struct TimerRing: View {
    let fraction: Double
    let state: TimerState
    var lineWidth: CGFloat

    public init(remaining: Int, period: Int, lineWidth: CGFloat = 3) {
        fraction = period > 0 ? Double(remaining) / Double(period) : 0
        state = TimerState(remaining: remaining)
        self.lineWidth = lineWidth
    }

    public var body: some View {
        ZStack {
            Circle().stroke(DS.Fill.primary, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(state.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 1), value: fraction)
                .animation(.easeInOut(duration: 0.2), value: state)
        }
        .padding(lineWidth / 2)
        .accessibilityLabel("tempo restante")
    }
}

/// Ícone do serviço: monograma na cor do grupo (fallback do pacote de ícones offline, Onda 2).
public struct ServiceIcon: View {
    let title: String
    let letter: String
    let color: Color
    let size: CGFloat

    public init(title: String, color: Color, size: CGFloat = 32) {
        self.title = title
        letter = title.first.map { String($0).uppercased() } ?? "?"
        self.color = color
        self.size = size
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
            .fill(color.gradient)
            .frame(width: size, height: size)
            .overlay {
                // Glifo da marca (Simple Icons) quando existe; senão, a inicial.
                if let glyph = IssuerCatalog.glyph(for: title) {
                    Image(nsImage: glyph)
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(.white)
                        .frame(width: size * 0.56, height: size * 0.56)
                } else {
                    Text(letter)
                        .font(.system(size: size * 0.47, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
            }
            .accessibilityHidden(true)
    }
}

/// Formata o código em blocos legíveis: 6 → "482 913", 8 → "4829 1305", Steam (5) inteiro.
public enum CodeFormat {
    public static func grouped(_ code: String) -> String {
        switch code.count {
        case 6, 8:
            let mid = code.index(code.startIndex, offsetBy: code.count / 2)
            return code[..<mid] + " " + code[mid...]
        case 7:
            let mid = code.index(code.startIndex, offsetBy: 3)
            return code[..<mid] + " " + code[mid...]
        default:
            return code
        }
    }
}

/// Toast flutuante (Figma 02 “Copy Toast”): ícone + mensagem + detalhe.
public struct ToastView: View {
    let systemImage: String
    let message: String
    let detail: String?

    public init(systemImage: String = "doc.on.clipboard", message: String, detail: String? = nil) {
        self.systemImage = systemImage
        self.message = message
        self.detail = detail
    }

    public var body: some View {
        HStack(spacing: DS.Space.s) {
            Image(systemName: systemImage).foregroundStyle(DS.accent)
            Text(message).foregroundStyle(DS.Label.primary)
            if let detail { Text(detail).foregroundStyle(DS.Label.tertiary).font(.callout) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(DS.separator, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.2), radius: 16, y: 8)
    }
}
