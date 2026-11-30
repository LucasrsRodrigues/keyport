import DesignSystem
import SwiftData
import SwiftUI
import Vault

extension AppSettings {
    /// Aba aberta nos Ajustes (a Saúde do cofre abre direto em Backup).
    static let settingsTab = "settings.tab"
}

extension AppServices {
    /// Saúde do cofre com o estado atual do backup automático.
    /// Bloqueado: devolve o último cálculo (não lê sementes do Keychain com o app trancado).
    public func health(now: Date = .now) -> VaultHealth {
        if isLocked, let lastHealth { return lastHealth }
        let health = library.health(backupEnabled: UserDefaults.standard.bool(forKey: AppSettings.backupAuto),
                                    lastBackup: backup.lastBackup, backupError: backup.lastError, now: now)
        lastHealth = health
        return health
    }
}

/// Saúde do cofre (Figma 11): alertas por gravidade, cada um com a sua ação.
struct HealthView: View {
    @Environment(AppServices.self) private var services
    @Environment(\.openSettings) private var openSettings
    @Query private var accounts: [AccountRecord]
    /// “Mostrar” uma conta: seleciona na lista de todas as contas.
    let onShow: (UUID) -> Void

    @State private var recoveryFor: AccountRecord?
    @State private var showAllNoRecovery = false

    var body: some View {
        // `accounts` só está aqui para a tela recalcular a cada mudança salva.
        let health = services.health()
        let _ = accounts.count
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                summary(health)
                if !health.expired.isEmpty { expiredCard(health.expired) }
                if let issue = health.backup { backupCard(issue) }
                if !health.duplicates.isEmpty { duplicatesCard(health.duplicates) }
                if !health.lowRecovery.isEmpty { lowRecoveryCard(health.lowRecovery) }
                if !health.noRecovery.isEmpty { noRecoveryCard(health.noRecovery) }
                if !health.isHealthy {
                    Text("“Não tem” esconde a conta só do alerta de códigos de recuperação (desfazer em Ajustes → Geral). Contas arquivadas não entram na contagem.")
                        .font(.footnote).foregroundStyle(DS.Label.tertiary)
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 18)
            .animation(.easeOut(duration: 0.15), value: health.count)
        }
        .background(DS.Background.content)
        .sheet(item: $recoveryFor) { RecoveryCodesSheet(record: $0) }
    }

    // MARK: Resumo

    private func summary(_ health: VaultHealth) -> some View {
        HStack(spacing: 14) {
            Image(systemName: health.isHealthy ? "checkmark.shield" : "exclamationmark.shield")
                .font(.system(size: 26))
                .foregroundStyle(health.isHealthy ? DS.Timer.ok : (health.important > 0 ? DS.Timer.danger : DS.Timer.warn))
            VStack(alignment: .leading, spacing: 2) {
                Text(health.isHealthy ? "Cofre saudável" : (health.count == 1 ? "1 alerta para revisar" : "\(health.count) alertas para revisar"))
                    .font(.title3.weight(.semibold))
                Text(summaryDetail(health)).font(.callout).foregroundStyle(DS.Label.secondary)
            }
            Spacer()
            if health.backup != nil { backupNowButton(prominent: true) }
        }
        .padding(16)
        .background(DS.Background.elevated, in: RoundedRectangle(cornerRadius: DS.Radius.l))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.l).strokeBorder(DS.separator, lineWidth: 0.5))
    }

    private func summaryDetail(_ health: VaultHealth) -> String {
        if health.isHealthy {
            let last = services.backup.lastBackup.map { "Último backup: \($0.formatted(date: .abbreviated, time: .shortened))." } ?? ""
            return "Nenhuma conta vencida, duplicada ou sem plano B. \(last)"
        }
        let rest = health.count - health.important
        var parts: [String] = []
        if health.important > 0 { parts.append(health.important == 1 ? "1 importante" : "\(health.important) importantes") }
        if rest > 0 { parts.append(rest == 1 ? "1 recomendação" : "\(rest) recomendações") }
        return parts.joined(separator: " · ") + ". Tudo é calculado aqui no Mac."
    }

    // MARK: Cards

    private func expiredCard(_ records: [AccountRecord]) -> some View {
        card("Contas de teste vencidas", "Projetos que acabaram: arquive para tirar da lista e do launcher.", tone: .danger, icon: "calendar.badge.exclamationmark") {
            Button(records.count == 1 ? "Arquivar" : "Arquivar todas") { archive(records) }
        } rows: {
            ForEach(records) { record in
                accountRow(record, detail: expiredDetail(record), badge: ("vencida", .danger)) {
                    Button("Arquivar") { archive([record]) }.buttonStyle(.link)
                }
            }
        }
    }

    private func expiredDetail(_ record: AccountRecord) -> String {
        let parts = [record.subtitle, record.client, record.group?.name,
                     record.expiresAt.map { "venceu em \($0.formatted(date: .abbreviated, time: .omitted))" }]
        return parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func backupCard(_ issue: VaultHealth.BackupIssue) -> some View {
        let (title, detail): (String, String) = switch issue {
        case .off: ("Backup automático desligado", "Sem backup, perder o Mac é perder os códigos. Ligue em Ajustes → Backup.")
        case .never: ("Nenhum backup feito ainda", "O backup automático está ligado, mas ainda não rodou. Confira a pasta e a senha.")
        case .stale(let days): ("Backup automático atrasado", "Último backup há \(days) dias. Sem backup, perder o Mac é perder os códigos.")
        case .failing(let error): ("O último backup falhou", error)
        }
        return card(title, detail, tone: .danger, icon: "archivebox") {
            Button("Ajustes de backup") { openBackupSettings() }
            if issue != .off { backupNowButton(prominent: true) }
        } rows: { EmptyView() }
    }

    private func duplicatesCard(_ groups: [[AccountRecord]]) -> some View {
        card("Contas duplicadas", "Mesmo segredo em mais de um lugar — normalmente sobra de importação.", tone: .warning, icon: "doc.on.doc") {
            EmptyView()
        } rows: {
            ForEach(groups, id: \.first?.id) { copies in
                let first = copies[0]
                let places = copies.compactMap { $0.group?.name }
                accountRow(first, detail: ([first.subtitle] + ["em " + ListFormatter.localizedString(byJoining: Array(Set(places)).sorted())]).filter { !$0.isEmpty }.joined(separator: " · "),
                           badge: ("\(copies.count) cópias", .warning)) {
                    Button("Mostrar") { onShow(first.id) }.buttonStyle(.link)
                    Button("Arquivar cópia") {
                        let n = services.library.archiveDuplicateCopies(copies)
                        services.show(message: n == 1 ? "1 cópia arquivada" : "\(n) cópias arquivadas", systemImage: "archivebox")
                    }
                    .buttonStyle(.link)
                }
            }
        }
    }

    private func lowRecoveryCard(_ records: [AccountRecord]) -> some View {
        card("Poucos códigos de recuperação", "Com 2 ou menos, gere novos no site antes que acabem.", tone: .warning, icon: "lifepreserver") {
            EmptyView()
        } rows: {
            ForEach(records) { record in
                accountRow(record, detail: [record.subtitle, "restam \(record.recoveryRemaining) de \(record.recoveryTotal)"].filter { !$0.isEmpty }.joined(separator: " · "),
                           badge: ("\(record.recoveryRemaining) restante\(record.recoveryRemaining == 1 ? "" : "s")", .warning)) {
                    Button("Ver códigos") { recoveryFor = record }.buttonStyle(.link)
                }
            }
        }
    }

    private func noRecoveryCard(_ records: [AccountRecord]) -> some View {
        let visible = showAllNoRecovery ? records : Array(records.prefix(3))
        return card("Sem códigos de recuperação", "Se perder o Mac e o backup, estes serviços não têm plano B.", tone: .neutral, icon: "lifepreserver") {
            EmptyView()
        } rows: {
            ForEach(visible) { record in
                accountRow(record, detail: [record.subtitle, record.group?.name].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "), badge: nil) {
                    Button("Adicionar…") { recoveryFor = record }.buttonStyle(.link)
                    Button("Não tem") { services.library.setNoRecoveryCodes(record, true) }
                        .buttonStyle(.link)
                        .help("O serviço não oferece códigos de recuperação: some deste alerta")
                }
            }
            if records.count > 3 {
                Button(showAllNoRecovery ? "Mostrar menos" : "Ver todas (\(records.count))") { showAllNoRecovery.toggle() }
                    .buttonStyle(.link)
                    .padding(.horizontal, 14).padding(.vertical, 8)
            }
        }
    }

    // MARK: Peças

    private enum Tone { case danger, warning, neutral }

    private func card(_ title: String, _ detail: String, tone: Tone, icon: String,
                      @ViewBuilder actions: () -> some View, @ViewBuilder rows: () -> some View) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .foregroundStyle(tone == .danger ? DS.Timer.danger : tone == .warning ? DS.Timer.warn : DS.Label.secondary)
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.body.weight(.semibold))
                    Text(detail).font(.callout).foregroundStyle(DS.Label.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                actions()
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(tone == .danger ? AnyShapeStyle(DS.Status.dangerSoft) : tone == .warning ? AnyShapeStyle(DS.Status.warningSoft) : AnyShapeStyle(DS.Fill.secondary))
            rows()
        }
        .background(DS.Background.elevated)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.l))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.l).strokeBorder(DS.separator, lineWidth: 0.5))
        .transition(.opacity)
    }

    private func accountRow(_ record: AccountRecord, detail: String, badge: (String, Tone)?, @ViewBuilder actions: () -> some View) -> some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 10) {
                ServiceIcon(title: record.title, color: IssuerCatalog.color(for: record.issuer) ?? GroupColor.named(record.group?.colorName ?? "gray").color, size: 20)
                VStack(alignment: .leading, spacing: 0) {
                    Text(record.title.isEmpty ? "Sem nome" : record.title)
                    if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(DS.Label.secondary) }
                }
                .lineLimit(1)
                Spacer()
                if let badge {
                    Text(badge.0)
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .foregroundStyle(badge.1 == .danger ? DS.Timer.danger : DS.Timer.warn)
                        .background(badge.1 == .danger ? DS.Status.dangerSoft : DS.Status.warningSoft, in: RoundedRectangle(cornerRadius: 4))
                }
                actions()
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
        }
    }

    private func backupNowButton(prominent: Bool) -> some View {
        Button(services.backup.running ? "Fazendo backup…" : "Fazer backup agora") {
            Task {
                if await services.backup.runNow() {
                    services.show(message: "Backup feito", detail: "\(services.backup.lastCount) contas", systemImage: "checkmark.circle")
                } else {
                    openBackupSettings()
                }
            }
        }
        .buttonStyle(.borderedProminent)
        .disabled(services.backup.running)
    }

    private func openBackupSettings() {
        UserDefaults.standard.set("backup", forKey: AppSettings.settingsTab)
        openSettings()
    }

    private func archive(_ records: [AccountRecord]) {
        let n = services.library.archiveExpired(records)
        services.show(message: n == 1 ? "1 conta arquivada" : "\(n) contas arquivadas", systemImage: "archivebox")
    }
}
