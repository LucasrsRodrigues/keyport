import DesignSystem
import SwiftUI

/// Janela bloqueada (Figma 10a). Cobre todo o conteúdo — nada de códigos por baixo.
struct LockScreenView: View {
    @Environment(AppServices.self) private var services
    @State private var shake = 0

    var body: some View {
        VStack(spacing: 12) {
            KeyportIcon(size: 110).frame(width: 88, height: 88)
            Text("Keyport está bloqueado").font(.title.weight(.regular))
            Text("Use Touch ID ou a senha do Mac para ver seus códigos.").foregroundStyle(DS.Label.secondary)
            Button(action: unlock) {
                Image(systemName: "touchid")
                    .font(.system(size: 30))
                    .foregroundStyle(DS.Timer.danger)
                    .frame(width: 56, height: 56)
                    .background(DS.Fill.selected, in: Circle())
            }
            .buttonStyle(.plain)
            .padding(.top, 12)
            .modifier(Shake(animatableData: CGFloat(shake)))
            Button("Desbloquear", action: unlock).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            if let lockedAt = services.lockedAt {
                Text("Bloqueado às \(lockedAt.formatted(date: .omitted, time: .shortened))")
                    .font(.subheadline).foregroundStyle(DS.Label.tertiary).padding(.top, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DS.Background.window)
        .task { unlock() }
    }

    private func unlock() {
        Task {
            if !(await services.unlock()) {
                withAnimation(.linear(duration: 0.24)) { shake += 1 }
            }
        }
    }
}

/// Balança 2× quando o Touch ID é cancelado (Figma 10 [2]).
struct Shake: GeometryEffect {
    var animatableData: CGFloat
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 8 * sin(animatableData * .pi * 4), y: 0))
    }
}
