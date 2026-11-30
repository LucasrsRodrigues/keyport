import AppKit
import DesignSystem
import SwiftUI
import UniformTypeIdentifiers
import Vault

/// Códigos de recuperação da conta (Figma 07). Ler pede Touch ID; gravar não.
struct RecoveryCodesSheet: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    let record: AccountRecord

    @State private var codes: [RecoveryCode] = []
    @State private var loaded = false
    @State private var error: String?
    @State private var pasting = false
    @State private var pasteText = ""

    private var remaining: Int { codes.filter { !$0.isUsed }.count }
    private var nextIndex: Int? { codes.firstIndex { !$0.isUsed } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ServiceIcon(title: record.title, color: IssuerCatalog.color(for: record.issuer) ?? GroupColor.named(record.group?.colorName ?? "gray").color)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Códigos de recuperação").font(.title3.weight(.semibold))
                    Text("\(record.title) · \(record.group?.name ?? "") · guardados no Keychain").font(.subheadline).foregroundStyle(DS.Label.secondary)
                }
            }

            if let error {
                Label(error, systemImage: "lock").foregroundStyle(DS.Timer.danger)
            } else if !loaded {
                HStack { ProgressView().controlSize(.small); Text("Aguardando Touch ID…").foregroundStyle(DS.Label.secondary) }
            } else if pasting || codes.isEmpty {
                pasteArea
            } else {
                list
            }

            HStack {
                if loaded && !codes.isEmpty && !pasting {
                    Button("Exportar .txt…", action: export).buttonStyle(.link)
                }
                Spacer()
                Button("Concluído") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520)
        .task { await load() }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Restam \(remaining) de \(codes.count)").font(.body.weight(.semibold))
                Spacer()
                Text("Clique num código para marcar/desmarcar como usado").font(.footnote).foregroundStyle(DS.Label.tertiary)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(Array(codes.enumerated()), id: \.element.id) { index, code in
                    cell(code, isNext: index == nextIndex).onTapGesture { toggle(index) }
                        .contextMenu {
                            Button("Copiar") { Clipboard.copy(code.code, clearAfter: services.clipboardClearAfter) }
                            Button(code.isUsed ? "Marcar como não usado" : "Marcar como usado") { toggle(index) }
                        }
                }
            }
            .padding(12)
            .background(DS.Fill.secondary, in: RoundedRectangle(cornerRadius: DS.Radius.l))
            HStack {
                Button("Copiar próximo e marcar usado", action: copyNext)
                    .buttonStyle(.borderedProminent)
                    .disabled(nextIndex == nil)
                Button("Colar novos códigos…") { pasting = true; pasteText = "" }
            }
            if remaining <= 2 {
                Label("Restam poucos códigos. Gere novos no site e cole aqui — os antigos deixam de valer lá.", systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DS.Status.warningSoft, in: RoundedRectangle(cornerRadius: DS.Radius.m))
            }
        }
    }

    private func cell(_ code: RecoveryCode, isNext: Bool) -> some View {
        HStack(spacing: 6) {
            Text(code.code)
                .font(DS.Font.codeCompact)
                .strikethrough(code.isUsed)
                .foregroundStyle(code.isUsed ? DS.Label.tertiary : DS.Label.primary)
            Spacer()
            if let used = code.usedAt {
                Image(systemName: "checkmark").font(.caption).foregroundStyle(DS.Label.tertiary)
                Text("usado \(used.formatted(.dateTime.day().month(.abbreviated)))").font(.caption2).foregroundStyle(DS.Label.tertiary)
            } else if isNext {
                Text("próximo").font(.caption.weight(.semibold)).foregroundStyle(DS.accent)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(isNext ? AnyShapeStyle(DS.Fill.selected) : AnyShapeStyle(DS.Background.elevated), in: RoundedRectangle(cornerRadius: DS.Radius.s))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.s).strokeBorder(isNext ? DS.accent : .clear, lineWidth: 1))
        .contentShape(Rectangle())
    }

    private var pasteArea: some View {
        let parsed = RecoveryCode.parse(pasteText)
        return VStack(alignment: .leading, spacing: 8) {
            Text(codes.isEmpty ? "Cole os códigos que o site mostrou ao ativar o MFA:" : "Cole a lista nova (substitui a atual):")
                .foregroundStyle(DS.Label.secondary)
            TextEditor(text: $pasteText)
                .font(.body.monospaced())
                .frame(height: 140)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(DS.Background.elevated, in: RoundedRectangle(cornerRadius: DS.Radius.s))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.s).strokeBorder(DS.separator, lineWidth: 0.5))
            HStack {
                Text(parsed.isEmpty ? "Um código por linha, espaço ou vírgula." : "\(parsed.count) código(s) reconhecido(s).")
                    .font(.footnote).foregroundStyle(DS.Label.secondary)
                Spacer()
                if !codes.isEmpty { Button("Cancelar") { pasting = false } }
                Button(codes.isEmpty ? "Guardar" : "Substituir") { replace(with: parsed) }
                    .disabled(parsed.isEmpty)
            }
        }
    }

    // MARK: Ações

    private func load() async {
        do {
            codes = try await services.library.recoveryCodes(for: record)
            loaded = true
        } catch {
            self.error = "Touch ID cancelado — os códigos continuam guardados."
        }
    }

    private func persist() {
        do { try services.library.setRecoveryCodes(codes, for: record) } catch { self.error = "\(error)" }
    }

    private func toggle(_ index: Int) {
        codes[index].usedAt = codes[index].isUsed ? nil : .now
        persist()
    }

    private func copyNext() {
        guard let index = nextIndex else { return }
        Clipboard.copy(codes[index].code, clearAfter: services.clipboardClearAfter)
        withAnimation(.easeInOut(duration: 0.25)) { codes[index].usedAt = .now }
        persist()
        services.show(message: "Código de recuperação copiado e marcado como usado", detail: "restam \(remaining)", systemImage: "lifepreserver")
    }

    private func replace(with parsed: [RecoveryCode]) {
        codes = parsed
        persist()
        pasting = false
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "\(record.title) — códigos de recuperação.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = codes.map { $0.isUsed ? "\($0.code)  (usado)" : $0.code }.joined(separator: "\n") + "\n"
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }
}
