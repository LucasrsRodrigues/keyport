import AppKit
import DesignSystem
import SwiftUI
import UniformTypeIdentifiers
import Vault

extension UTType {
    static let keyportBackup = UTType(filenameExtension: BackupCrypto.fileExtension, conformingTo: .json) ?? .json
}

/// Senha para exportar, restaurar ou definir a do backup automático.
struct BackupPasswordSheet: View {
    enum Mode {
        case export(group: GroupRecord?)
        case restore(URL)
        case autoPassword
    }

    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    let mode: Mode
    @State private var password = ""
    @State private var confirm = ""
    @State private var working = false
    @State private var error: String?

    private var needsConfirm: Bool { if case .restore = mode { false } else { true } }
    private var valid: Bool {
        if case .restore = mode { return !password.isEmpty }
        return password.count >= BackupCrypto.minimumPasswordLength && password == confirm
    }

    private var title: String {
        switch mode {
        case .export(let group): group.map { "Exportar “\($0.name)”" } ?? "Exportar backup"
        case .restore(let url): "Restaurar \(url.lastPathComponent)"
        case .autoPassword: "Senha do backup automático"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title3.weight(.semibold))
            Text(explanation).font(.callout).foregroundStyle(DS.Label.secondary).fixedSize(horizontal: false, vertical: true)
            SecureField("Senha do backup", text: $password).textFieldStyle(.roundedBorder)
            if needsConfirm {
                SecureField("Confirmar senha", text: $confirm).textFieldStyle(.roundedBorder)
                if !password.isEmpty && password.count < BackupCrypto.minimumPasswordLength {
                    Text("Mínimo de \(BackupCrypto.minimumPasswordLength) caracteres.").font(.footnote).foregroundStyle(DS.Timer.warn)
                } else if !confirm.isEmpty && password != confirm {
                    Text("As senhas não conferem.").font(.footnote).foregroundStyle(DS.Timer.warn)
                }
            }
            if let error { Text(error).font(.callout).foregroundStyle(DS.Timer.danger) }
            HStack {
                if working { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(actionTitle, action: run).keyboardShortcut(.defaultAction).disabled(!valid || working)
            }
        }
        .padding(22)
        .frame(width: 420)
    }

    private var explanation: String {
        switch mode {
        case .export: "O arquivo .keyportbackup vai cifrado (AES-256-GCM, chave derivada da senha). Inclui sementes, senhas e códigos de recuperação. Sem a senha não dá para abrir — ela não é a do Mac."
        case .restore: "Contas que já existem no Keyport (mesmo segredo) são puladas. Grupos com o mesmo nome são reaproveitados."
        case .autoPassword: "Usada pelo backup automático, que roda sozinho; fica guardada no Keychain. Anote em lugar seguro: sem ela os backups não abrem."
        }
    }

    private var actionTitle: String {
        switch mode {
        case .export: "Exportar…"
        case .restore: "Restaurar"
        case .autoPassword: "Salvar"
        }
    }

    private func run() {
        error = nil
        switch mode {
        case .autoPassword:
            do { try services.backup.setAutoPassword(password); dismiss() } catch { self.error = "\(error)" }
        case .export(let group):
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.keyportBackup]
            let stamp = Date().formatted(.iso8601.year().month().day())
            panel.nameFieldStringValue = "\(group?.name ?? "Keyport") \(stamp).\(BackupCrypto.fileExtension)"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            working = true
            Task {
                defer { working = false }
                do {
                    try await services.backup.export(to: url, password: password, group: group)
                    services.show(message: "Backup exportado", detail: url.lastPathComponent, systemImage: "square.and.arrow.up")
                    dismiss()
                } catch {
                    self.error = "Não exportou: \(error)"
                }
            }
        case .restore(let url):
            working = true
            Task {
                defer { working = false }
                do {
                    let summary = try await services.backup.restore(from: url, password: password)
                    var detail = "\(summary.skippedDuplicates) já existia(m)"
                    if summary.invalid > 0 { detail += ", \(summary.invalid) inválida(s)" }
                    services.show(message: "\(summary.added) conta(s) restaurada(s)", detail: detail, systemImage: "checkmark.circle")
                    dismiss()
                } catch {
                    self.error = "\(error)"
                }
            }
        }
    }
}
