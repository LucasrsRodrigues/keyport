import AppKit
import DesignSystem
import OTPKit
import SwiftData
import SwiftUI
import Vault

/// Painel de detalhes da conta (Figma 01, Inspector). Edita direto o registro (salva sozinho).
struct InspectorView: View {
    let accountID: UUID?
    @Query private var accounts: [AccountRecord]

    var body: some View {
        if let record = accounts.first(where: { $0.id == accountID }) {
            InspectorContent(record: record).id(record.id)
        } else {
            ContentUnavailableView("Nenhuma conta selecionada", systemImage: "key",
                                   description: Text("Clique numa conta para ver os detalhes. O clique também copia o código."))
        }
    }
}

private struct InspectorContent: View {
    @Environment(AppServices.self) private var services
    @Bindable var record: AccountRecord
    @Query(sort: [SortDescriptor(\GroupRecord.order), SortDescriptor(\GroupRecord.createdAt)]) private var groups: [GroupRecord]

    @State private var newPassword = ""
    @State private var editingPassword = false
    @State private var revealed: String?
    @State private var revealTask: Task<Void, Never>?
    @State private var showRecovery = false
    @State private var confirmDelete = false

    private var color: Color { IssuerCatalog.color(for: record.issuer) ?? GroupColor.named(record.group?.colorName ?? "gray").color }

    private var kindSummary: String {
        switch record.otpKind {
        case .totp(let p): "TOTP \(record.algorithm) · \(record.digits) dígitos · \(p)s"
        case .hotp(let c): "HOTP \(record.algorithm) · contador \(c)"
        case .steam: "Steam Guard · 30s"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                codeCard
                section("CONTA", "person.crop.circle") {
                    field("Serviço") { TextField("", text: $record.issuer, prompt: Text("GitHub")).onSubmit(save) }
                    field("Conta") { TextField("", text: $record.name, prompt: Text("e-mail ou usuário")).onSubmit(save) }
                    field("Grupo") {
                        Picker("", selection: Binding(get: { record.group?.id }, set: { id in
                            if let group = groups.first(where: { $0.id == id }) { services.library.move(record, to: group) }
                        })) {
                            ForEach(groups) { Text($0.name).tag(Optional($0.id)) }
                        }
                        .labelsHidden()
                    }
                }
                credentials
                testAccount
                recovery
                section("NOTAS", "note.text") {
                    TextEditor(text: $record.notes)
                        .font(.callout)
                        .frame(minHeight: 54, maxHeight: 120)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .background(DS.Background.elevated, in: RoundedRectangle(cornerRadius: DS.Radius.s))
                        .overlay(RoundedRectangle(cornerRadius: DS.Radius.s).strokeBorder(DS.separator, lineWidth: 0.5))
                }
                footer
            }
            .padding(16)
        }
        .background(DS.Background.sidebar)
        .onChange(of: record.issuer) { save() }
        .onChange(of: record.name) { save() }
        .onChange(of: record.email) { save() }
        .onChange(of: record.url) { save() }
        .onChange(of: record.notes) { save() }
        .onChange(of: record.client) { save() }
        .onChange(of: record.expiresAt) { save() }
        .onDisappear { revealTask?.cancel() }
        .sheet(isPresented: $showRecovery) { RecoveryCodesSheet(record: record) }
        .confirmationDialog("Excluir \(record.title)?", isPresented: $confirmDelete) {
            Button("Excluir conta", role: .destructive) { try? services.library.delete(record) }
        } message: {
            Text("A semente, a senha e os códigos de recuperação são apagados do Keychain. Confirme que o MFA foi desativado ou migrado no site.")
        }
    }

    // MARK: Partes

    private var header: some View {
        HStack(spacing: 10) {
            ServiceIcon(title: record.title, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(record.title.isEmpty ? "Sem nome" : record.title).font(.title3.weight(.semibold)).lineLimit(1)
                Text(kindSummary).font(.subheadline).foregroundStyle(DS.Label.secondary)
            }
            Spacer()
            Button { Task { await services.showTransferQR(record) } } label: { Image(systemName: "qrcode") }
                .buttonStyle(.plain)
                .foregroundStyle(DS.Label.secondary)
                .help("Mostrar QR para transferir (Touch ID)")
            Button { services.library.setFavorite(record, !record.isFavorite) } label: {
                Image(systemName: record.isFavorite ? "star.fill" : "star").foregroundStyle(DS.Timer.warn)
            }
            .buttonStyle(.plain)
            .help(record.isFavorite ? "Remover dos favoritos" : "Adicionar aos favoritos")
        }
    }

    private var codeCard: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let display = services.display(for: record, at: context.date)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    if display?.locked == true {
                        Text("••• •••").font(DS.Font.codeHero).foregroundStyle(DS.Label.tertiary)
                        Spacer()
                        Button("Mostrar") { Task { _ = await services.authorize(record, reason: "mostrar o código de \(record.title)") } }
                            .help("Grupo protegido: pede Touch ID")
                    } else if let code = display?.code {
                        Text(CodeFormat.grouped(code))
                            .font(DS.Font.codeHero)
                            .foregroundStyle(display?.isExpiring == true ? AnyShapeStyle(DS.Timer.danger) : AnyShapeStyle(DS.code))
                            .contentTransition(.numericText())
                            .animation(.easeInOut(duration: 0.25), value: code)
                            .textSelection(.enabled)
                    } else {
                        Text("••• •••").font(DS.Font.codeHero).foregroundStyle(DS.Label.tertiary)
                    }
                    Spacer()
                    if let remaining = display?.remaining, let period = display?.period {
                        TimerRing(remaining: remaining, period: period, lineWidth: 3.5).frame(width: 28, height: 28)
                        Text("\(remaining)s").font(.callout.monospacedDigit()).foregroundStyle(DS.Label.secondary)
                    }
                }
                if let next = display?.next {
                    Text("próximo  \(CodeFormat.grouped(next))").font(DS.Font.codeSmall).foregroundStyle(DS.Label.tertiary)
                }
                HStack(spacing: 8) {
                    Button(display?.hotpCounter != nil ? "Gerar e copiar" : "Copiar código") { services.copyCode(record) }
                        .buttonStyle(.borderedProminent)
                    if !record.email.isEmpty { Button("E-mail") { services.copyEmail(record) }.help("Copiar e-mail") }
                    if record.hasPassword { Button("Senha") { Task { await services.copyPassword(record) } }.help("Copiar senha (Touch ID)") }
                    Spacer()
                    Menu {
                        Button("Sequência e-mail → senha → código") { Task { await services.sequence.start(record) } }
                            .disabled(record.email.isEmpty && !record.hasPassword)
                        Button("Digitar código no app anterior") { Task { await services.typeCode(record) } }
                    } label: { Image(systemName: "keyboard") }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .help("Sequência (⌃⌘V cola e avança) e Digitar código")
                }
            }
            .padding(14)
            .background(DS.Background.elevated, in: RoundedRectangle(cornerRadius: DS.Radius.l))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.l).strokeBorder(DS.separator, lineWidth: 0.5))
        }
    }

    private var credentials: some View {
        section("CREDENCIAIS (OPCIONAL)", "key") {
            field("E-mail") {
                HStack {
                    TextField("", text: $record.email, prompt: Text("e-mail ou usuário de login"))
                    if !record.email.isEmpty { iconButton("doc.on.doc", "Copiar e-mail") { services.copyEmail(record) } }
                }
            }
            field("Senha") { passwordField }
            field("URL") {
                HStack {
                    TextField("", text: $record.url, prompt: Text("https://…"))
                    if let url = URL(string: record.url), url.scheme?.hasPrefix("http") == true {
                        iconButton("arrow.up.right.square", "Abrir no navegador") { NSWorkspace.shared.open(url) }
                    }
                }
            }
            if record.hasPassword {
                Label("Senha + MFA no mesmo lugar deixa de ser “segundo fator”. Ideal para contas de teste de clientes; evite em contas pessoais críticas.",
                      systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .padding(8)
                    .background(DS.Status.warningSoft, in: RoundedRectangle(cornerRadius: DS.Radius.m))
            }
        }
    }

    /// Contas de teste de clientes (Onda 9): cliente/projeto e validade, aviso 7 dias antes.
    private var testAccount: some View {
        section("CONTA DE TESTE", "calendar.badge.clock") {
            field("Cliente") {
                TextField("", text: $record.client, prompt: Text("cliente ou projeto (opcional)"))
            }
            field("Validade") {
                HStack {
                    Toggle("", isOn: Binding(get: { record.expiresAt != nil }, set: { on in
                        record.expiresAt = on ? (record.expiresAt ?? Calendar.current.date(byAdding: .day, value: 30, to: .now)) : nil
                    }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    if let date = record.expiresAt {
                        DatePicker("", selection: Binding(get: { date }, set: { record.expiresAt = $0 }), displayedComponents: .date)
                            .labelsHidden()
                            .datePickerStyle(.field)
                    } else {
                        Text("Sem validade").foregroundStyle(DS.Label.tertiary)
                    }
                    Spacer()
                }
            }
            switch record.expiry() {
            case .expired:
                expiryBanner("Venceu em \(record.expiresAt?.formatted(date: .abbreviated, time: .omitted) ?? ""). Arquive se o projeto acabou.",
                             style: DS.Status.dangerSoft, archive: true)
            case .soon(let days):
                expiryBanner(days == 0 ? "Vence hoje." : "Vence em \(days) dia\(days == 1 ? "" : "s").", style: DS.Status.warningSoft, archive: false)
            default:
                EmptyView()
            }
        }
    }

    private func expiryBanner(_ text: String, style: some ShapeStyle, archive: Bool) -> some View {
        HStack {
            Label(text, systemImage: "calendar.badge.exclamationmark").font(.callout)
            Spacer()
            if archive && !record.archived {
                Button("Arquivar") { services.library.setArchived(record, true) }
            }
        }
        .padding(8)
        .background(style, in: RoundedRectangle(cornerRadius: DS.Radius.m))
    }

    @ViewBuilder private var passwordField: some View {
        if record.hasPassword && !editingPassword {
            HStack {
                Text(revealed ?? "••••••••••")
                    .font(.body.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                iconButton(revealed == nil ? "eye" : "eye.slash", revealed == nil ? "Mostrar senha (Touch ID)" : "Ocultar") { toggleReveal() }
                iconButton("doc.on.doc", "Copiar senha (Touch ID)") { Task { await services.copyPassword(record) } }
                Menu {
                    Button("Alterar senha…") { editingPassword = true; newPassword = "" }
                    Button("Remover senha", role: .destructive) { try? services.library.setPassword(nil, for: record); revealed = nil }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
            }
        } else {
            HStack {
                SecureField("", text: $newPassword, prompt: Text(editingPassword ? "nova senha" : "opcional"))
                    .onSubmit(savePassword)
                if !newPassword.isEmpty { Button("Salvar", action: savePassword) }
                if editingPassword { Button("Cancelar") { editingPassword = false; newPassword = "" } }
            }
        }
    }

    private var recovery: some View {
        section("CÓDIGOS DE RECUPERAÇÃO", "lifepreserver") {
            HStack {
                if record.recoveryTotal == 0 {
                    Text("Nenhum guardado").foregroundStyle(DS.Label.secondary)
                } else {
                    Text("Restam \(record.recoveryRemaining) de \(record.recoveryTotal)")
                    if record.recoveryUsed > 0 {
                        Text("\(record.recoveryUsed) usado\(record.recoveryUsed == 1 ? "" : "s")")
                            .font(.footnote.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(record.recoveryRemaining <= 2 ? AnyShapeStyle(DS.Status.warningSoft) : AnyShapeStyle(DS.Fill.secondary),
                                        in: RoundedRectangle(cornerRadius: 4))
                            .foregroundStyle(record.recoveryRemaining <= 2 ? DS.Timer.warn : DS.Label.secondary)
                    }
                }
                Spacer()
                Button(record.recoveryTotal == 0 ? "Adicionar…" : "Ver…") { showRecovery = true }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(DS.Background.elevated, in: RoundedRectangle(cornerRadius: DS.Radius.s))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.s).strokeBorder(DS.separator, lineWidth: 0.5))
        }
    }

    private var footer: some View {
        HStack {
            Button(record.archived ? "Restaurar" : "Arquivar") { services.library.setArchived(record, !record.archived) }
            Spacer()
            Button("Excluir…", role: .destructive) { confirmDelete = true }.foregroundStyle(DS.Timer.danger)
        }
        .padding(.top, 4)
    }

    // MARK: Peças

    private func section(_ title: String, _ icon: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(DS.Label.secondary)
            content()
        }
    }

    private func field(_ label: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label).font(.callout).foregroundStyle(DS.Label.secondary).frame(width: 58, alignment: .trailing)
            content().textFieldStyle(.roundedBorder)
        }
    }

    private func iconButton(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .buttonStyle(.borderless)
            .help(help)
    }

    // MARK: Ações

    private func save() { try? services.library.context.save() }

    private func savePassword() {
        guard !newPassword.isEmpty else { return }
        do {
            try services.library.setPassword(newPassword, for: record)
            services.show(message: "Senha guardada no Keychain", systemImage: "key")
            newPassword = ""
            editingPassword = false
            revealed = nil
        } catch {
            services.show(message: "Não foi possível guardar a senha", detail: "\(error)", systemImage: "exclamationmark.triangle")
        }
    }

    /// Mostra a senha por 10 s e volta a mascarar (Figma 01 [8]).
    private func toggleReveal() {
        if revealed != nil { revealed = nil; revealTask?.cancel(); return }
        revealTask?.cancel()
        revealTask = Task {
            guard let password = try? await services.library.password(for: record) else { return }
            revealed = password
            try? await Task.sleep(for: .seconds(10))
            if !Task.isCancelled { revealed = nil }
        }
    }
}
