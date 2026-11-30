import AppKit
import DesignSystem
import OTPKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import Vault

/// O que o campo de texto entendeu (link, segredo, exportação do Google ou erro).
enum AccountInput: Equatable {
    case empty
    case link(OTPAccount)
    case secret(Data)
    case migration(String)
    case invalid(String)

    static func parse(_ raw: String) -> AccountInput {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return .empty }
        if text.lowercased().hasPrefix("otpauth-migration://") { return .migration(text) }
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

enum CodeType: String, CaseIterable, Identifiable {
    case totp = "TOTP", hotp = "HOTP", steam = "Steam"
    var id: String { rawValue }
}

/// Adicionar conta (Figma 03): QR da tela, colar link/imagem, manual, avançado e aviso de duplicada.
struct AddAccountSheet: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @Query(sort: [SortDescriptor(\GroupRecord.order), SortDescriptor(\GroupRecord.createdAt)]) private var groups: [GroupRecord]
    let preferredGroupID: UUID?
    let onAdded: (AccountRecord) -> Void
    /// Abre a importação em lote (exportação do Google) com os QRs já lidos.
    let onImport: ([String]) -> Void
    /// QR/otpauth vindos de fora (oferta da área de transferência).
    var initialPayloads: [String] = []

    enum Mode: String, CaseIterable, Identifiable {
        case screen = "Ler QR da tela", paste = "Colar link / imagem", manual = "Manual"
        var id: String { rawValue }
    }

    enum Status: Equatable {
        case scanning
        case read(String)
        case choose([String])
        case migration([String])
        case error(String)
    }

    @State private var mode = Mode.screen
    @State private var status: Status?
    @State private var linkText = ""
    @State private var secretText = ""
    @State private var dropTargeted = false
    @State private var showAdvanced = false

    @State private var secret: Data?
    @State private var issuer = ""
    @State private var name = ""
    @State private var groupID: UUID?
    @State private var type = CodeType.totp
    @State private var algorithm = OTPAlgorithm.sha1
    @State private var digits = 6
    @State private var period = 30
    @State private var counter = "0"
    @State private var expiresOn = false
    @State private var expiresAt = Calendar.current.date(byAdding: .day, value: 90, to: .now) ?? .now
    @State private var duplicateTitle: String?
    @State private var saveError: String?

    private var canAdd: Bool {
        secret != nil && groupID != nil && !(issuer.trimmed.isEmpty && name.trimmed.isEmpty)
            && (type != .hotp || UInt64(counter) != nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Adicionar conta").font(.title2.weight(.semibold))
            Picker("", selection: $mode) {
                ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            source
            statusView

            Form {
                TextField("Serviço", text: $issuer, prompt: Text("GitHub, AWS…"))
                TextField("Conta", text: $name, prompt: Text("e-mail ou usuário"))
                Picker("Grupo", selection: $groupID) {
                    ForEach(groups) { group in
                        Text(group.name).tag(Optional(group.id))
                    }
                }
                LabeledContent("Validade") {
                    HStack {
                        Toggle("", isOn: $expiresOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
                        if expiresOn {
                            DatePicker("", selection: $expiresAt, in: Date.now..., displayedComponents: .date)
                                .labelsHidden().datePickerStyle(.field)
                        } else {
                            Text("Sem validade · ex.: fim do projeto").foregroundStyle(DS.Label.tertiary)
                        }
                    }
                }
            }
            .formStyle(.columns)

            DisclosureGroup(isExpanded: $showAdvanced) {
                advanced.padding(.top, 8)
            } label: {
                HStack {
                    Text("Avançado").font(.body.weight(.semibold))
                    Text(advancedSummary).foregroundStyle(DS.Label.tertiary).font(.callout)
                }
            }

            if let duplicateTitle {
                warning("Já existe \(duplicateTitle) com este segredo. Adicionar de novo cria uma cópia da mesma conta.")
            }
            if let saveError { Text(saveError).font(.callout).foregroundStyle(DS.Timer.danger) }

            HStack {
                Button("Importar de outro app…") { onImport([]) }.buttonStyle(.link)
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(duplicateTitle == nil ? "Adicionar" : "Adicionar mesmo assim", action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canAdd)
            }
        }
        .padding(24)
        .frame(width: 560)
        .onAppear {
            groupID = preferredGroupID ?? groups.first?.id
            applyGroupValidity()
            if !initialPayloads.isEmpty { handlePayloads(initialPayloads, source: "copiado") }
        }
        .onChange(of: groupID) { applyGroupValidity() }
        .onDrop(of: [.fileURL, .image], isTargeted: $dropTargeted, perform: handleDrop)
        .onChange(of: linkText) { handleText(linkText) }
        .onChange(of: secretText) { handleManualSecret() }
        .onChange(of: secret) { updateDuplicate() }
        .onChange(of: type) { if type == .steam { digits = 5 } else if digits == 5 { digits = 6 } }
    }

    // MARK: Fontes

    @ViewBuilder private var source: some View {
        switch mode {
        case .screen:
            VStack(spacing: 8) {
                Image(systemName: "viewfinder").font(.system(size: 28)).foregroundStyle(DS.accent)
                Text("Leia o QR que está visível na tela").font(.body.weight(.semibold))
                Text("Deixe o QR aberto no navegador (ou no espelhamento do iPhone) e clique em Ler. Também dá para arrastar uma imagem aqui.")
                    .font(.callout).foregroundStyle(DS.Label.secondary).multilineTextAlignment(.center)
                HStack {
                    Button("Ler QR da tela", action: scanScreen).buttonStyle(.borderedProminent).disabled(status == .scanning)
                    ContinuityCameraButton(title: "Câmera do iPhone") { image in scanImages([image]) }
                        .fixedSize()
                        .help("Tirar foto do QR com o iPhone ou iPad (Continuity Camera)")
                    Button("Abrir imagem…", action: openImages)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(18)
            .background(dropTargeted ? AnyShapeStyle(DS.Fill.selected) : AnyShapeStyle(DS.Fill.secondary), in: RoundedRectangle(cornerRadius: DS.Radius.l))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.l).strokeBorder(dropTargeted ? DS.accent : DS.separator, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
        case .paste:
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    TextField("otpauth://… ou o segredo do site", text: $linkText)
                        .textFieldStyle(.roundedBorder)
                        .font(.body.monospaced())
                    Button("Colar", action: pasteFromClipboard)
                }
                Text("Aceita o link do QR, o segredo em texto ou uma imagem copiada (print do QR). ⌘V no campo também funciona.")
                    .font(.subheadline).foregroundStyle(DS.Label.secondary)
            }
        case .manual:
            VStack(alignment: .leading, spacing: 6) {
                TextField("Segredo (ex.: JBSW Y3DP EHPK 3PXP)", text: $secretText)
                    .textFieldStyle(.roundedBorder)
                    .font(.body.monospaced())
                Text("É o código de configuração que o site mostra em “não consigo ler o QR”. Ajuste o tipo em Avançado se o site pedir.")
                    .font(.subheadline).foregroundStyle(DS.Label.secondary)
            }
        }
    }

    @ViewBuilder private var statusView: some View {
        switch status {
        case .none:
            EmptyView()
        case .scanning:
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Procurando QR…").foregroundStyle(DS.Label.secondary) }
        case .read(let summary):
            banner(summary, systemImage: "checkmark", style: DS.Status.successSoft)
        case .error(let message):
            VStack(alignment: .leading, spacing: 6) {
                banner(message, systemImage: "exclamationmark.triangle", style: DS.Status.dangerSoft)
                if message.contains("Gravação de Tela") {
                    Button("Abrir Ajustes de Gravação de Tela") { QRScanner.openScreenRecordingSettings() }
                }
            }
        case .migration(let payloads):
            HStack {
                banner("Este QR é uma exportação do Google Authenticator (várias contas).", systemImage: "square.stack.3d.up", style: DS.Fill.selected)
                Button("Importar…") { onImport(payloads) }.buttonStyle(.borderedProminent)
            }
        case .choose(let links):
            VStack(alignment: .leading, spacing: 6) {
                Text("\(links.count) QR de MFA na tela — escolha um:").font(.callout).foregroundStyle(DS.Label.secondary)
                ForEach(links, id: \.self) { link in
                    if let account = try? OTPAccount(uri: link) {
                        Button { apply(account) } label: {
                            Label(account.issuer.map { "\($0) · \(account.name)" } ?? account.name, systemImage: "qrcode")
                        }
                        .buttonStyle(.link)
                    }
                }
            }
        }
    }

    private func banner(_ text: String, systemImage: String, style: some ShapeStyle) -> some View {
        Label(text, systemImage: systemImage)
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(style, in: RoundedRectangle(cornerRadius: DS.Radius.m))
    }

    private func warning(_ text: String) -> some View {
        banner(text, systemImage: "exclamationmark.triangle", style: DS.Status.warningSoft)
    }

    // MARK: Avançado

    private var advancedSummary: String {
        switch type {
        case .steam: return "Steam · 5 caracteres · 30s"
        case .hotp: return "HOTP · \(algorithm.rawValue) · \(digits) dígitos · contador \(counter)"
        case .totp: return "\(algorithm.rawValue) · \(digits) dígitos · \(period)s · TOTP"
        }
    }

    private var advanced: some View {
        Form {
            Picker("Tipo", selection: $type) {
                ForEach(CodeType.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            if type != .steam {
                Picker("Algoritmo", selection: $algorithm) {
                    ForEach(OTPAlgorithm.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Picker("Dígitos", selection: $digits) {
                    Text("6").tag(6); Text("7").tag(7); Text("8").tag(8)
                }
                .pickerStyle(.segmented)
            }
            if type == .totp {
                Picker("Período", selection: $period) {
                    Text("30 s").tag(30); Text("60 s").tag(60)
                }
                .pickerStyle(.segmented)
            }
            if type == .hotp {
                TextField("Contador", text: $counter)
            }
        }
        .formStyle(.columns)
    }

    // MARK: Ações

    private func scanScreen() {
        status = .scanning
        Task {
            do {
                handlePayloads(try await QRScanner.scanScreen(), source: "na tela")
            } catch {
                status = .error("\(error)")
            }
        }
    }

    private func openImages() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        scanImages(panel.urls.compactMap(QRScanner.image(at:)))
    }

    private func scanImages(_ images: [CGImage]) {
        guard !images.isEmpty else { status = .error("Não consegui abrir a imagem."); return }
        status = .scanning
        Task { handlePayloads(await QRScanner.scanInBackground(images), source: "na imagem") }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers where provider.canLoadObject(ofClass: URL.self) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, let image = QRScanner.image(at: url) else { return }
                Task { @MainActor in scanImages([image]) }
            }
        }
        return !providers.isEmpty
    }

    private func pasteFromClipboard() {
        if let text = NSPasteboard.general.string(forType: .string), !text.isEmpty {
            linkText = text
        } else {
            scanImages(QRScanner.images())
        }
    }

    /// Decide o que fazer com os QRs lidos (Figma 03 [1][2][4]).
    private func handlePayloads(_ payloads: [String], source: String) {
        let migrations = payloads.filter { $0.lowercased().hasPrefix("otpauth-migration://") }
        let links = payloads.filter { $0.lowercased().hasPrefix("otpauth://") }
        if !migrations.isEmpty {
            status = .migration(migrations)
        } else if links.count == 1, let account = try? OTPAccount(uri: links[0]) {
            apply(account)
        } else if links.count > 1 {
            status = .choose(links)
        } else if !payloads.isEmpty {
            status = .error("O QR \(source) não é de MFA (não começa com otpauth://).")
        } else {
            status = .error("Nenhum QR encontrado \(source). Deixe o QR inteiro visível, sem nada por cima, e tente de novo.")
        }
    }

    private func handleText(_ text: String) {
        switch AccountInput.parse(text) {
        case .empty: status = nil
        case .link(let account): apply(account)
        case .secret(let data): secret = data; status = .read("Segredo válido. Preencha o serviço ou a conta.")
        case .migration(let uri): status = .migration([uri])
        case .invalid(let message): secret = nil; status = .error(message)
        }
    }

    private func handleManualSecret() {
        let text = secretText.trimmed
        guard !text.isEmpty else { secret = nil; status = nil; return }
        if let data = Base32.decode(text), data.count >= 5 {
            secret = data
            status = nil
        } else {
            secret = nil
            status = .error("Segredo inválido: use as letras A–Z e os números 2–7 (espaços são ignorados).")
        }
    }

    private func apply(_ account: OTPAccount) {
        secret = account.secret
        issuer = account.issuer ?? ""
        name = account.name
        algorithm = account.algorithm
        digits = account.digits
        switch account.kind {
        case .totp(let p): type = .totp; period = p
        case .hotp(let c): type = .hotp; counter = String(c)
        case .steam: type = .steam
        }
        let what = [account.issuer, account.name].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        status = .read("QR lido: \(what) · \(advancedSummary)")
    }

    /// Validade padrão do grupo (Figma 04 [5]) preenche o campo; dá para mudar antes de adicionar.
    private func applyGroupValidity() {
        guard let group = groups.first(where: { $0.id == groupID }) else { return }
        expiresOn = group.defaultValidityDays > 0
        if expiresOn, let date = Calendar.current.date(byAdding: .day, value: group.defaultValidityDays, to: .now) { expiresAt = date }
    }

    private func updateDuplicate() {
        guard let secret, let existing = services.library.findDuplicate(secret: secret) else { duplicateTitle = nil; return }
        duplicateTitle = "\(existing.title) (\(existing.group?.name ?? "sem grupo"))"
    }

    private func add() {
        guard canAdd, let secret, let group = groups.first(where: { $0.id == groupID }) else { return }
        let kind: OTPKind = switch type {
        case .totp: .totp(period: period)
        case .hotp: .hotp(counter: UInt64(counter) ?? 0)
        case .steam: .steam
        }
        let account = OTPAccount(issuer: issuer.trimmed.isEmpty ? nil : issuer.trimmed, name: name.trimmed,
                                 secret: secret, algorithm: algorithm, digits: digits, kind: kind)
        do {
            let record = try services.library.add(account, to: group)
            record.expiresAt = expiresOn ? expiresAt : nil
            try? services.library.context.save()
            services.show(message: "\(record.title) adicionada em \(group.name)", systemImage: "checkmark.circle")
            onAdded(record)
            dismiss()
        } catch {
            saveError = "Não foi possível salvar no Keychain: \(error)"
        }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
