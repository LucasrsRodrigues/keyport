import SwiftUI

// Marca do Keyport (Figma, página 03, componentes Brand/*): a escotilha da família Shellport
// com a fechadura âmbar e o anel de tempo do TOTP dentro. Mesmas medidas do Figma, numa tela de 1024.

private let violet = Color(hex: 0x7C3AED)
private let indigo = Color(hex: 0x1E1B4B)
private let amber = Color(hex: 0xFBBF24)

/// Ícone do app desenhado em vetor. `size` é o lado do quadro (1024 no Figma).
public struct KeyportIcon: View {
    let size: CGFloat
    public init(size: CGFloat = 1024) { self.size = size }

    public var body: some View {
        let k = size / 1024
        ZStack(alignment: .topLeading) {
            // Squircle na grade de ícones do macOS (824 com margem de 100).
            RoundedRectangle(cornerRadius: 185 * k, style: .continuous)
                .fill(LinearGradient(colors: [violet, indigo], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 824 * k, height: 824 * k)
                .shadow(color: .black.opacity(0.3), radius: 14 * k, y: 12 * k)
                .offset(x: 100 * k, y: 100 * k)
            // Anel metálico.
            Circle()
                .fill(LinearGradient(colors: [Color(hex: 0xF8FAFC), Color(hex: 0x94A3B8)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 600 * k, height: 600 * k)
                .offset(x: 212 * k, y: 212 * k)
            // Oito parafusos.
            ForEach(0..<8, id: \.self) { i in
                let a = Double(i) * .pi / 4 - .pi / 2
                Circle()
                    .fill(LinearGradient(colors: [Color(hex: 0xCBD5E1), Color(hex: 0x475569)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 34 * k, height: 34 * k)
                    .offset(x: (512 + 267.5 * cos(a) - 17) * k, y: (512 + 267.5 * sin(a) - 17) * k)
            }
            // Vidro escuro.
            Circle()
                .fill(LinearGradient(colors: [Color(hex: 0x2E1065), Color(hex: 0x05010F)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Circle().strokeBorder(Color(hex: 0x0F172A), lineWidth: 6 * k))
                .frame(width: 470 * k, height: 470 * k)
                .offset(x: 277 * k, y: 277 * k)
            // Anel de tempo: trilho + arco âmbar (72%). Espessura 0.14 × raio 190 ≈ 26.6.
            let ring: CGFloat = 26.6
            Circle()
                .stroke(Color.white.opacity(0.1), lineWidth: ring * k)
                .frame(width: (380 - ring) * k, height: (380 - ring) * k)
                .offset(x: (322 + ring / 2) * k, y: (322 + ring / 2) * k)
            Circle()
                .trim(from: 0, to: 0.72)
                .stroke(amber, style: StrokeStyle(lineWidth: ring * k))
                .rotationEffect(.degrees(-90))
                .frame(width: (380 - ring) * k, height: (380 - ring) * k)
                .offset(x: (322 + ring / 2) * k, y: (322 + ring / 2) * k)
            // Fechadura.
            KeyholeShape()
                .fill(amber)
                .frame(width: 160 * k, height: 220 * k)
                .offset(x: 432 * k, y: 394 * k)
            // Reflexo no vidro.
            Ellipse()
                .fill(Color.white.opacity(0.06))
                .frame(width: 300 * k, height: 150 * k)
                .rotationEffect(.degrees(-25))
                .offset(x: 330 * k, y: 300 * k)
        }
        .frame(width: size, height: size, alignment: .topLeading)
    }
}

/// Fechadura no quadro 160×220 do Figma (círculo r 62 + trapézio com cantos arredondados).
struct KeyholeShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 160, sy = rect.height / 220
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy) }
        var path = Path()
        path.addEllipse(in: CGRect(origin: p(18, 8), size: CGSize(width: 124 * sx, height: 124 * sy)))
        path.move(to: p(52, 100))
        path.addLine(to: p(108, 100))
        path.addLine(to: p(128, 196))
        path.addQuadCurve(to: p(116, 210), control: p(130, 210))
        path.addLine(to: p(44, 210))
        path.addQuadCurve(to: p(32, 196), control: p(30, 210))
        path.closeSubpath()
        return path
    }
}

/// Ícone de template da barra de menu (18 pt): escotilha + anel + fechadura. Use `.foregroundStyle(.primary)`.
public struct KeyportMenuBarIcon: View {
    public init() {}
    public var body: some View {
        Canvas { ctx, size in
            let k = size.width / 18
            ctx.stroke(Path(ellipseIn: CGRect(x: 1.4 * k, y: 1.4 * k, width: 15.2 * k, height: 15.2 * k)),
                       with: .foreground, lineWidth: 1.5 * k)
            var arc = Path()
            arc.addArc(center: CGPoint(x: 9 * k, y: 9 * k), radius: 5.8 * k,
                       startAngle: .degrees(-90), endAngle: .degrees(165), clockwise: false)
            ctx.stroke(arc, with: .foreground, style: StrokeStyle(lineWidth: 1.3 * k, lineCap: .round))
            ctx.fill(Path(ellipseIn: CGRect(x: 7.3 * k, y: 6.1 * k, width: 3.4 * k, height: 3.4 * k)), with: .foreground)
            var body = Path()
            body.move(to: CGPoint(x: 8.1 * k, y: 9.2 * k))
            body.addLine(to: CGPoint(x: 9.9 * k, y: 9.2 * k))
            body.addLine(to: CGPoint(x: 10.5 * k, y: 12.4 * k))
            body.addLine(to: CGPoint(x: 7.5 * k, y: 12.4 * k))
            body.closeSubpath()
            ctx.fill(body, with: .foreground)
        }
        .frame(width: 18, height: 18)
    }
}

/// Banner do README (1280×640, Figma “README banner”).
public struct KeyportBanner: View {
    public init() {}
    public var body: some View {
        ZStack(alignment: .leading) {
            LinearGradient(colors: [indigo, Color(hex: 0x6D28D9)], startPoint: .topLeading, endPoint: .bottomTrailing)
            HStack(spacing: 0) {
                KeyportIcon(size: 1024 * 0.36)
                    .padding(.leading, 60)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Keyport").font(.system(size: 104, weight: .bold)).tracking(-2).foregroundStyle(.white)
                    Text("Códigos MFA nativos para macOS").font(.system(size: 38)).foregroundStyle(Color(hex: 0xDDD6FE)).padding(.top, 6)
                    Text("Grupos · Barra de menu · Spotlight · Touch ID · Offline")
                        .font(.system(size: 24, weight: .medium)).foregroundStyle(amber).padding(.top, 30)
                }
                .padding(.leading, 41)
            }
        }
        .frame(width: 1280, height: 640)
    }
}

import AppKit

extension KeyportMenuBarIcon {
    /// Imagem de template (preto + alpha) para o rótulo do MenuBarExtra; o macOS inverte no modo escuro.
    @MainActor public static let templateImage: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.set()
            let ring = NSBezierPath(ovalIn: NSRect(x: 1.4, y: 1.4, width: 15.2, height: 15.2))
            ring.lineWidth = 1.5
            ring.stroke()
            let arc = NSBezierPath()
            arc.appendArc(withCenter: NSPoint(x: 9, y: 9), radius: 5.8, startAngle: -90, endAngle: 165, clockwise: false)
            arc.lineWidth = 1.3
            arc.lineCapStyle = .round
            arc.stroke()
            NSBezierPath(ovalIn: NSRect(x: 7.3, y: 6.1, width: 3.4, height: 3.4)).fill()
            let body = NSBezierPath()
            body.move(to: NSPoint(x: 8.1, y: 9.2))
            body.line(to: NSPoint(x: 9.9, y: 9.2))
            body.line(to: NSPoint(x: 10.5, y: 12.4))
            body.line(to: NSPoint(x: 7.5, y: 12.4))
            body.close()
            body.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Keyport"
        return image
    }()
}

/// Fundo da janela do .dmg (660×400, Figma 03 “Fundo do .dmg”). Os ícones ficam em (165,190) e (495,190),
/// posicionados pelo scripts/release.sh; aqui só o fundo, a seta e as instruções.
public struct KeyportDMGBackground: View {
    public init() {}
    public var body: some View {
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [indigo, Color(hex: 0x6D28D9)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Text("Arraste o Keyport para Aplicativos")
                .font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 660).offset(y: 44)
            Path { p in
                p.move(to: CGPoint(x: 269, y: 190)); p.addLine(to: CGPoint(x: 389, y: 190))
                p.move(to: CGPoint(x: 369, y: 172)); p.addLine(to: CGPoint(x: 391, y: 190)); p.addLine(to: CGPoint(x: 369, y: 208))
            }
            .stroke(amber, style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
            Text("Na primeira abertura: Ajustes do Sistema → Privacidade e Segurança → Abrir Mesmo Assim")
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Color(hex: 0xDDD6FE))
                .frame(width: 660).offset(y: 336)
            LinearGradient(colors: [violet, amber], startPoint: .leading, endPoint: .trailing)
                .frame(width: 660, height: 6).offset(y: 394)
        }
        .frame(width: 660, height: 400, alignment: .topLeading)
    }
}
