import DesignSystem
import OTPKit
import SwiftData
import SwiftUI
import Vault

/// Lista de contas do grupo selecionado (Figma 01, Account List), atualizada a cada segundo.
struct AccountListView: View {
    @Environment(AppServices.self) private var services
    let selection: SidebarSelection
    let search: String
    @Binding var selectedAccountID: UUID?
    let onAdd: () -> Void
    @Query(sort: [SortDescriptor(\AccountRecord.order), SortDescriptor(\AccountRecord.createdAt)]) private var all: [AccountRecord]
    @Query(sort: [SortDescriptor(\GroupRecord.order), SortDescriptor(\GroupRecord.createdAt)]) private var groups: [GroupRecord]

    private var records: [AccountRecord] {
        Library.sorted(all.filter { selection.contains($0) && AccountSearch.matches($0, query: search) })
    }

    /// Contas vencidas visíveis nesta seção (não aparece em Arquivadas).
    private var expired: [AccountRecord] {
        selection == .archived ? [] : records.filter { $0.expiry().isExpired }
    }

    /// Conta de teste vencida aparece e é arquivada em 1 clique (critério da Onda 9).
    private var expiredBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "calendar.badge.exclamationmark").foregroundStyle(DS.Timer.danger)
            Text(expired.count == 1 ? "1 conta de teste vencida: \(expired[0].title)" : "\(expired.count) contas de teste vencidas")
                .font(.callout)
            Spacer()
            Button(expired.count == 1 ? "Arquivar" : "Arquivar todas") {
                let count = services.library.archiveExpired(expired)
                services.show(message: count == 1 ? "1 conta arquivada" : "\(count) contas arquivadas", systemImage: "archivebox")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(DS.Status.dangerSoft)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    var body: some View {
        VStack(spacing: 0) {
            if !expired.isEmpty { expiredBanner }
            if records.isEmpty && !search.trimmed.isEmpty {
                ContentUnavailableView.search(text: search)
            } else if records.isEmpty && selection != .all && !(selection.isGroup) {
                ContentUnavailableView(selection == .favorites ? "Nenhum favorito" : "Nada arquivado",
                                       systemImage: selection == .favorites ? "star" : "archivebox",
                                       description: Text(selection == .favorites ? "Marque contas com a estrela no painel de detalhes ou pelo menu de contexto." : "Contas arquivadas saem da lista e da barra de menu, mas o segredo continua guardado."))
            } else if records.isEmpty {
                ContentUnavailableView {
                    Label("Nenhuma conta aqui", systemImage: "key")
                } description: {
                    Text("Cole um link otpauth:// ou o segredo do site para começar.")
                } actions: {
                    Button("Adicionar conta (⌘N)", action: onAdd).buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        AccountRows(records: records, groups: groups, date: context.date, services: services, selectedID: $selectedAccountID)
                            .padding(10)
                    }
                }
            }
            Divider()
            Text("Clique copia o código e mostra os detalhes · arraste para um grupo para mover · ⌘F busca")
                .font(.subheadline)
                .foregroundStyle(DS.Label.tertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
        }
        .background(DS.Background.content)
    }
}

/// Linhas da lista. Separado da view com @Query para poder ser renderizado em snapshots.
struct AccountRows: View {
    let records: [AccountRecord]
    let groups: [GroupRecord]
    let date: Date
    let services: AppServices
    var selectedID: Binding<UUID?> = .constant(nil)

    var body: some View {
        LazyVStack(spacing: 2) {
            ForEach(records) { record in
                AccountRow(record: record, display: services.display(for: record, at: date), groups: groups, services: services,
                           isSelected: selectedID.wrappedValue == record.id, onSelect: { selectedID.wrappedValue = record.id })
                    .draggable(record.id.uuidString)
            }
        }
    }
}

/// Linha de conta (Figma 07, componente Account Row).
struct AccountRow: View {
    let record: AccountRecord
    let display: CodeDisplay?
    let groups: [GroupRecord]
    let services: AppServices
    var isSelected = false
    var onSelect: () -> Void = {}
    @State private var hovering = false
    @State private var flash = false
    @State private var confirmDelete = false

    /// Cor de marca do serviço (embutida) ou, sem correspondência, a cor do grupo.
    private var color: Color { IssuerCatalog.color(for: record.issuer) ?? GroupColor.named(record.group?.colorName ?? "gray").color }

    var body: some View {
        HStack(spacing: 12) {
            ServiceIcon(title: record.title, color: color)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(record.title).font(.body.weight(.semibold)).foregroundStyle(DS.Label.primary)
                    if record.isFavorite { Image(systemName: "star.fill").font(.caption2).foregroundStyle(DS.Timer.warn) }
                    if record.hasPassword { Image(systemName: "key.fill").font(.caption2).foregroundStyle(DS.Label.tertiary).help("Tem senha guardada") }
                    if let badge = expiry.badge { expiryBadge(badge) }
                }
                if !record.subtitle.isEmpty {
                    Text(record.subtitle).font(.callout).foregroundStyle(DS.Label.secondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 12)
            codeStack
            trailing
            Button { copy() } label: {
                Image(systemName: "doc.on.doc")
                    .frame(width: 26, height: 26)
                    .background(hovering ? AnyShapeStyle(DS.Fill.primary) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .foregroundStyle(DS.Label.secondary)
            .help("Copiar código")
        }
        .padding(.horizontal, 12)
        .frame(height: 60)
        .background(rowBackground, in: RoundedRectangle(cornerRadius: DS.Radius.m))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { copy() }
        .contextMenu { menu }
        .confirmationDialog("Excluir \(record.title)?", isPresented: $confirmDelete) {
            Button("Excluir conta", role: .destructive) { try? services.library.delete(record) }
        } message: {
            Text("O segredo é apagado do Keychain. Sem ele você não gera mais códigos desta conta — confirme que o MFA foi desativado ou migrado no site.")
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Copia o código")
    }

    private var expiry: Expiry { record.expiry() }

    private func expiryBadge(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(expiry.isExpired ? AnyShapeStyle(DS.Status.dangerSoft) : AnyShapeStyle(DS.Status.warningSoft), in: RoundedRectangle(cornerRadius: 4))
            .foregroundStyle(expiry.isExpired ? DS.Timer.danger : DS.Timer.warn)
            .help(record.expiresAt.map { "Validade: \($0.formatted(date: .long, time: .omitted))" } ?? "")
    }

    private var rowBackground: AnyShapeStyle {
        if flash || isSelected { return AnyShapeStyle(DS.Fill.selected) }
        return hovering ? AnyShapeStyle(DS.Fill.secondary) : AnyShapeStyle(.clear)
    }

    @ViewBuilder private var codeStack: some View {
        VStack(alignment: .trailing, spacing: 0) {
            if display?.locked == true {
                Text("••• •••").font(DS.Font.codeRow).foregroundStyle(DS.Label.tertiary)
            } else if let display, let code = display.code {
                Text(CodeFormat.grouped(code))
                    .font(DS.Font.codeRow)
                    .foregroundStyle(display.isExpiring ? AnyShapeStyle(DS.Timer.danger) : AnyShapeStyle(DS.code))
                    .contentTransition(.numericText())
                    .animation(.easeInOut(duration: 0.25), value: code)
                    // Esconder até passar o mouse (opção do grupo, Figma 01 [6]).
                    .blur(radius: blurred ? 6 : 0)
                    .animation(.easeOut(duration: 0.15), value: blurred)
                if display.isExpiring, let next = display.next, !blurred {
                    Text("próximo  \(CodeFormat.grouped(next))")
                        .font(DS.Font.codeSmall)
                        .foregroundStyle(DS.Label.secondary)
                        .transition(.opacity.combined(with: .offset(y: 4)))
                }
            } else if let counter = display?.hotpCounter {
                Text("••• •••").font(DS.Font.codeRow).foregroundStyle(DS.Label.tertiary)
                Text("HOTP #\(counter) · clique para gerar").font(DS.Font.codeSmall).foregroundStyle(DS.Label.secondary)
            } else {
                Text("segredo indisponível").font(.callout).foregroundStyle(DS.Timer.danger)
            }
        }
        .animation(.easeOut(duration: 0.18), value: display?.isExpiring)
    }

    private var blurred: Bool { record.group?.blurCodesUntilHover == true && !hovering }

    @ViewBuilder private var trailing: some View {
        if display?.locked == true {
            Image(systemName: "touchid").foregroundStyle(DS.Label.tertiary).frame(width: 20, height: 20).help("Grupo protegido: copiar pede Touch ID")
        } else if let remaining = display?.remaining, let period = display?.period {
            TimerRing(remaining: remaining, period: period).frame(width: 20, height: 20)
        } else {
            Image(systemName: "arrow.clockwise").foregroundStyle(DS.Label.tertiary).frame(width: 20, height: 20)
        }
    }

    @ViewBuilder private var menu: some View {
        Button("Copiar código") { copy() }
        if !record.email.isEmpty { Button("Copiar e-mail") { services.copyEmail(record) } }
        if record.hasPassword { Button("Copiar senha") { Task { await services.copyPassword(record) } } }
        if !record.email.isEmpty || record.hasPassword {
            Button("Iniciar sequência (e-mail → senha → código)") { Task { await services.sequence.start(record) } }
        }
 Button("Mostrar QR para transferir…") { Task { await services.showTransferQR(record) } }
        Divider()
        Button(record.isFavorite ? "Remover dos favoritos" : "Adicionar aos favoritos") { services.library.setFavorite(record, !record.isFavorite) }
        Button(record.archived ? "Restaurar" : "Arquivar") { services.library.setArchived(record, !record.archived) }
        Menu("Mover para") {
            ForEach(groups) { group in
                Button(group.name) { services.library.move(record, to: group) }
                    .disabled(group.id == record.group?.id)
            }
        }
        Divider()
        Button("Excluir conta…", role: .destructive) { confirmDelete = true }
    }

    private func copy() {
        onSelect()
        services.copyCode(record)
        withAnimation(.easeOut(duration: 0.12)) { flash = true }
        Task {
            try? await Task.sleep(for: .milliseconds(160))
            withAnimation(.easeOut(duration: 0.2)) { flash = false }
        }
    }
}

/// Entradas para a ferramenta Snapshots (renderiza a lista sem abrir o app).
@MainActor
public enum SnapshotViews {
    public static func accountList(services: AppServices, date: Date) -> some View {
        let groups = services.library.groups()
        return AccountRows(records: services.library.accounts(), groups: groups, date: date, services: services)
            .padding(10)
            .frame(width: 660)
            .background(DS.Background.content)
            .environment(services)
    }
}
