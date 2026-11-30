import AppKit
import DesignSystem
import OTPKit
import SwiftData
import SwiftUI
import Vault

/// O que o campo principal da sheet entendeu.
enum AccountInput: Equatable {
    case empty
    case link(OTPAccount)
    case secret(Data)
    case invalid(String)

    static func parse(_ raw: String) -> AccountInput {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return .empty }
        if text.lowercased().hasPrefix("otpauth-migration://") {
            return .invalid("Exportação do Google: a importação em lote chega na próxima versão.")
        }
        if text.lowercased().hasPrefix("otpauth://") {
            do { return .link(try OTPAccount(uri: text)) } catch { return .invalid(Self.message(for: error)) }
        }
        guard let secret = Base32.decode(text), secret.count >= 5 else {
            return .invalid("Segredo inválido: use as letras A–Z e os números 2–7 (espaços são ignorados).")
        }
        return .secret(secret)
    }

    static func message(for error: Error) -> String {
        switch error as? OTPAuthURIError {
        case .missingSecret: "O link não tem o parâmetro secret."
        case .invalidSecret: "O segredo do link não é Base32 válido."
        case .unsupportedType(let t): "Tipo “\(t)” não suportado (use totp ou hotp)."
        case .invalidParameter(let p): "Parâmetro inválido no link: \(p)."
        default: "Link otpauth:// inválido."
        }
    }
}

/// Adicionar conta — versão da Onda 1 (Figma 03): colar link ou segredo. QR da tela e importação na Onda 2.
struct AddAccountSheet: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @Query(sort: [SortDescriptor(\GroupRecord.order), SortDescriptor(\GroupRecord.createdAt)]) private var groups: [GroupRecord]
    let preferredGroupID: UUID?
    let onAdded: (AccountRecord) -> Void

    @State private var input = ""
    @State private var issuer = ""
    @State private var name = ""
    @State private var groupID: UUID?
    @State private var error: String?

    private var parsed: AccountInput { AccountInput.parse(input) }

    private var canAdd: Bool {
        guard groupID != nil else { return false }
        switch parsed {
        case .link: return true
        case .secret: return !(issuer.isEmpty && name.isEmpty)
        default: return false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Adicionar conta").font(.title2.weight(.semibold))

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    TextField("Link otpauth:// ou segredo do site", text: $input)
                        .textFieldStyle(.roundedBorder)
                        .font(.body.monospaced())
                    Button("Colar") {
                        if let text = NSPasteboard.general.string(forType: .string) { input = text }
                    }
                }
                feedback
            }

            Form {
                TextField("Serviço", text: $issuer, prompt: Text("GitHub, AWS…"))
                TextField("Conta", text: $name, prompt: Text("e-mail ou usuário"))
                Picker("Grupo", selection: $groupID) {
                    ForEach(groups) { group in
                        Label {
                            Text(group.name)
                        } icon: {
                            Image(systemName: "circle.fill").foregroundStyle(GroupColor.named(group.colorName).color)
                        }
                        .tag(Optional(group.id))
                    }
                }
            }
            .formStyle(.columns)

            Text("Ler QR da tela, arrastar imagem e importar do Google chegam na próxima versão.")
                .font(.subheadline)
                .foregroundStyle(DS.Label.tertiary)

            if let error {
                Text(error).font(.callout).foregroundStyle(DS.Timer.danger)
            }

            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Adicionar", action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canAdd)
            }
        }
        .padding(24)
        .frame(width: 540)
        .onAppear { groupID = preferredGroupID ?? groups.first?.id }
        .onChange(of: input) {
            if case .link(let account) = parsed {
                issuer = account.issuer ?? ""
                name = account.name
            }
        }
    }

    @ViewBuilder private var feedback: some View {
        switch parsed {
        case .empty:
            Text("Cole o link do QR (otpauth://…) ou o código de configuração que o site mostra em “não consigo ler o QR”.")
                .font(.subheadline).foregroundStyle(DS.Label.secondary)
        case .link(let account):
            Label(summary(account), systemImage: "checkmark")
                .font(.callout)
                .foregroundStyle(DS.Label.primary)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(DS.Status.successSoft, in: RoundedRectangle(cornerRadius: DS.Radius.m))
        case .secret:
            Text("Segredo válido · TOTP SHA1 · 6 dígitos · 30 s. Preencha o serviço ou a conta.")
                .font(.subheadline).foregroundStyle(DS.Label.secondary)
        case .invalid(let message):
            Text(message).font(.subheadline).foregroundStyle(DS.Timer.danger)
        }
    }

    private func summary(_ account: OTPAccount) -> String {
        let kind = switch account.kind {
        case .totp(let p): "TOTP \(p)s"
        case .hotp: "HOTP"
        case .steam: "Steam"
        }
        return "Link lido: \([account.issuer, account.name].compactMap { $0 }.joined(separator: " · ")) · \(account.algorithm.rawValue) · \(account.digits) dígitos · \(kind)"
    }

    private func add() {
        guard canAdd, let group = groups.first(where: { $0.id == groupID }) else { return }
        var account: OTPAccount
        switch parsed {
        case .link(let a): account = a
        case .secret(let secret): account = OTPAccount(name: "", secret: secret)
        default: return
        }
        account.issuer = issuer.trimmingCharacters(in: .whitespaces).isEmpty ? nil : issuer.trimmingCharacters(in: .whitespaces)
        account.name = name.trimmingCharacters(in: .whitespaces)
        do {
            let record = try services.library.add(account, to: group)
            services.show(message: "\(record.title) adicionada em \(group.name)", systemImage: "checkmark.circle")
            onAdded(record)
            dismiss()
        } catch {
            self.error = "Não foi possível salvar no Keychain: \(error)"
        }
    }
}
