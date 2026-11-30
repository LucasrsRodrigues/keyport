import DesignSystem
import Foundation
import Observation
import OTPKit
import SwiftData
import SwiftUI
import Vault

/// Recadastro guiado (Figma 06b): Authy e Microsoft Authenticator não exportam. Para cada serviço,
/// desativar e reativar o 2FA no site, ler o novo QR aqui e confirmar com um código de teste.
/// O progresso fica salvo (UserDefaults; só nomes e URLs, nunca segredos).
@MainActor
@Observable
public final class GuidedMigration {
    public enum Source: String, Codable, CaseIterable, Identifiable, Sendable {
        case authy = "Authy"
        case microsoft = "Microsoft Authenticator"
        public var id: String { rawValue }
    }

    public struct Entry: Codable, Identifiable, Equatable, Sendable {
        public var id = UUID()
        public var source: Source
        public var name: String
        public var url: String = ""
        /// Conta criada no Keyport ao ler o novo QR (ainda falta o código de teste).
        public var accountID: UUID?
        public var done = false
    }

    static let storageKey = "import.guided.entries"
    @ObservationIgnored private let defaults: UserDefaults
    public private(set) var entries: [Entry] = []

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey), let saved = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = saved
        }
    }

    public func entries(for source: Source) -> [Entry] { entries.filter { $0.source == source } }

    public func progress(for source: Source) -> (done: Int, total: Int) {
        let list = entries(for: source)
        return (list.filter(\.done).count, list.count)
    }

    public func add(_ name: String, url: String = "", source: Source) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !entries.contains(where: { $0.source == source && $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) else { return }
        entries.append(Entry(source: source, name: trimmed, url: url.trimmingCharacters(in: .whitespacesAndNewlines)))
        save()
    }

    public func remove(_ id: UUID) {
        entries.removeAll { $0.id == id }
        save()
    }

    public func attach(_ accountID: UUID, to id: UUID) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].accountID = accountID
        save()
    }

    /// Marca como concluída só se o código digitado for o atual (ou o da janela vizinha) da conta nova.
    @discardableResult
    public func complete(_ id: UUID, code: String, otp: OTPAccount, at date: Date = .now) -> Bool {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return false }
        guard Self.isValid(code, for: otp, at: date) else { return false }
        entries[i].done = true
        save()
        return true
    }

    public func clearDone(_ source: Source) {
        entries.removeAll { $0.source == source && $0.done }
        save()
    }

    static func isValid(_ typed: String, for otp: OTPAccount, at date: Date) -> Bool {
        let code = typed.filter { !$0.isWhitespace }.uppercased()
        guard !code.isEmpty else { return false }
        let period = TimeInterval(otp.kind.period ?? 30)
        return [-period, 0, period].contains { otp.code(at: date.addingTimeInterval($0)).uppercased() == code }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) { defaults.set(data, forKey: Self.storageKey) }
    }
}

/// Sheet do recadastro guiado (Figma 06b).
struct GuidedMigrationSheet: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @Query(sort: [SortDescriptor(\GroupRecord.order), SortDescriptor(\GroupRecord.createdAt)]) private var groups: [GroupRecord]

    @State private var store = GuidedMigration()
    @State private var source = GuidedMigration.Source.authy
    @State private var groupID: UUID?
    @State private var newName = ""
    @State private var newURL = ""
    @State private var testCodes: [UUID: String] = [:]
    @State private var errors: [UUID: String] = [:]
    @State private var scanning: UUID?

    private var list: [GuidedMigration.Entry] { store.entries(for: source) }
    private var progress: (done: Int, total: Int) { store.progress(for: source) }
    /// A primeira pendente fica em destaque, como no Figma.
    private var currentID: UUID? { list.first { !$0.done }?.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Recadastro guiado — \(source == .authy ? "Authy" : "Microsoft")").font(.title2.weight(.semibold))
                Spacer()
                Picker("", selection: $source) {
                    ForEach(GuidedMigration.Source.allCases) { Text($0 == .authy ? "Authy" : "Microsoft").tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            Text("\(source.rawValue) não exporta as contas. Para cada serviço: no site, desative e reative o 2FA, leia o novo QR aqui e digite um código de teste.")
                .font(.callout).foregroundStyle(DS.Label.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("\(progress.done) de \(progress.total) concluídas").font(.callout)
                    Spacer()
                    Text("progresso salvo").font(.footnote).foregroundStyle(DS.Label.tertiary)
                }
                ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
            }

            ScrollView {
                VStack(spacing: 2) {
                    ForEach(list) { entry in row(entry) }
                    if list.isEmpty {
                        Text("Liste os serviços que estão no \(source == .authy ? "Authy" : "Microsoft Authenticator") (abra o app no celular e copie os nomes).")
                            .font(.callout).foregroundStyle(DS.Label.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                    }
                }
            }
            .frame(minHeight: 120, maxHeight: 300)

            HStack {
                TextField("Serviço (ex.: Binance)", text: $newName).onSubmit(addEntry)
                TextField("URL de segurança (opcional)", text: $newURL).onSubmit(addEntry)
                Button("Adicionar", action: addEntry).disabled(newName.trimmed.isEmpty)
            }
            .textFieldStyle(.roundedBorder)

            Label("Só remova a conta do \(source == .authy ? "Authy" : "Microsoft") depois de testar o novo código aqui. O Keyport pede um código de teste antes de marcar como concluída.",
                  systemImage: "exclamationmark.triangle")
                .font(.callout)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Status.warningSoft, in: RoundedRectangle(cornerRadius: DS.Radius.m))

            HStack {
                Picker("Contas novas em", selection: $groupID) {
                    ForEach(groups) { Text($0.name).tag(Optional($0.id)) }
                }
                .fixedSize()
                if progress.done > 0 { Button("Limpar concluídas") { store.clearDone(source) } }
                Spacer()
                Button("Continuar depois") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 620)
        .onAppear { groupID = groups.first { $0.name == "Pessoal" }?.id ?? groups.first?.id }
    }

    @ViewBuilder private func row(_ entry: GuidedMigration.Entry) -> some View {
        let record = entry.accountID.flatMap { id in services.library.allAccounts().first { $0.id == id } }
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: entry.done ? "checkmark.square.fill" : "square")
                    .foregroundStyle(entry.done ? DS.accent : DS.Label.tertiary)
                ServiceIcon(title: entry.name, color: IssuerCatalog.color(for: entry.name) ?? GroupColor.gray.color, size: 20)
                VStack(alignment: .leading, spacing: 0) {
                    Text(entry.name).foregroundStyle(entry.done ? DS.Label.tertiary : DS.Label.primary)
                    Text(record.map { "no Keyport: \($0.title)\($0.subtitle.isEmpty ? "" : " · \($0.subtitle)")" } ?? (entry.url.isEmpty ? "ainda não lido" : entry.url))
                        .font(.footnote).foregroundStyle(DS.Label.secondary).lineLimit(1)
                }
                Spacer()
                if !entry.done {
                    if let url = URL(string: entry.url), url.scheme?.hasPrefix("http") == true {
                        Button("Abrir site") { NSWorkspace.shared.open(url) }
                    }
                    if scanning == entry.id {
                        ProgressView().controlSize(.small)
                    } else {
                        Button(record == nil ? "Ler QR…" : "Ler de novo") { scan(entry) }
                            .buttonStyle(.borderedProminent)
                            .tint(entry.id == currentID ? DS.accent : .gray)
                    }
                }
                Menu {
                    Button("Remover da lista", role: .destructive) { store.remove(entry.id) }
                } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
            }
            if let record, !entry.done { testRow(entry, record) }
            if let error = errors[entry.id] { Text(error).font(.callout).foregroundStyle(DS.Timer.danger) }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(entry.id == currentID ? AnyShapeStyle(DS.Fill.selected) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: DS.Radius.m))
    }

    /// Conta lida: o código para digitar no site e o campo do código de teste.
    private func testRow(_ entry: GuidedMigration.Entry, _ record: AccountRecord) -> some View {
        HStack(spacing: 8) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let code = services.display(for: record, at: context.date)?.code ?? "••• •••"
                Text("Digite no site: \(CodeFormat.grouped(code))").font(.callout.monospacedDigit())
            }
            Button("Copiar") { services.copyCode(record) }
            Spacer()
            TextField("código aceito pelo site", text: Binding(get: { testCodes[entry.id] ?? "" }, set: { testCodes[entry.id] = $0 }))
                .textFieldStyle(.roundedBorder)
                .frame(width: 170)
                .onSubmit { complete(entry, record) }
            Button("Concluir") { complete(entry, record) }.disabled((testCodes[entry.id] ?? "").trimmed.isEmpty)
        }
        .padding(.leading, 30)
    }

    private func addEntry() {
        store.add(newName, url: newURL, source: source)
        newName = ""
        newURL = ""
    }

    /// Lê o novo QR da tela e já cria a conta (para não perder o segredo se a sessão parar no meio).
    private func scan(_ entry: GuidedMigration.Entry) {
        scanning = entry.id
        errors[entry.id] = nil
        Task {
            defer { scanning = nil }
            do {
                let links = try await QRScanner.scanScreen().filter { $0.lowercased().hasPrefix("otpauth://") }
                guard let link = links.first, var otp = try? OTPAccount(uri: link) else {
                    errors[entry.id] = "Nenhum QR de MFA na tela. Deixe o novo QR do site visível e tente de novo."
                    return
                }
                if otp.issuer == nil { otp.issuer = entry.name }
                if let existing = services.library.findDuplicate(secret: otp.secret) {
                    store.attach(existing.id, to: entry.id)
                    return
                }
                guard let group = groups.first(where: { $0.id == groupID }) ?? groups.first else { return }
                let record = try services.library.add(otp, to: group)
                if !entry.url.isEmpty, record.url.isEmpty { record.url = entry.url; try? services.library.context.save() }
                store.attach(record.id, to: entry.id)
            } catch {
                errors[entry.id] = "\(error)"
            }
        }
    }

    private func complete(_ entry: GuidedMigration.Entry, _ record: AccountRecord) {
        guard let otp = try? services.library.otp(for: record) else { return }
        if store.complete(entry.id, code: testCodes[entry.id] ?? "", otp: otp) {
            errors[entry.id] = nil
            services.show(message: "\(entry.name) recadastrada", systemImage: "checkmark.circle")
        } else {
            errors[entry.id] = "Esse código não bate com a conta nova. Confira se leu o QR certo."
        }
    }
}
