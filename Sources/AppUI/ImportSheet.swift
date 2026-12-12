import AppKit
import DesignSystem
import Importers
import OTPKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import Vault

/// Pedido para abrir a importação, com QRs já lidos (por exemplo, vindos de “Adicionar conta”).
struct ImportRequest: Identifiable {
    let id = UUID()
    var payloads: [String] = []
}

/// De onde importar (Figma 06a).
enum ImportSource: String, CaseIterable, Identifiable {
    case google, proton, twoFAS, aegis, ente, bitwarden, onePassword, sekura, guided
    var id: String { rawValue }

    var name: String {
        switch self {
        case .google: "Google Authenticator"
        case .proton: "Proton Authenticator"
        case .twoFAS: "2FAS"
        case .aegis: "Aegis"
        case .ente: "Ente Auth"
        case .bitwarden: "Bitwarden"
        case .onePassword: "1Password"
        case .sekura: "Sekura"
        case .guided: "Authy / Microsoft"
        }
    }

    var detail: String {
        switch self {
        case .google: "QR de exportação"
        case .proton, .aegis, .bitwarden: "arquivo .json"
        case .twoFAS: "arquivo .2fas"
        case .ente: "arquivo .txt"
        case .onePassword: "arquivo .1pux"
        case .sekura: "arquivo .json"
        case .guided: "recadastro guiado"
        }
    }

    var letter: String {
        switch self {
        case .google: "G"
        case .proton: "P"
        case .twoFAS: "2"
        case .aegis: "A"
        case .ente: "E"
        case .bitwarden: "B"
        case .onePassword: "1"
        case .sekura: "S"
        case .guided: "!"
        }
    }

    var color: UInt32 {
        switch self {
        case .google: 0x4285F4
        case .proton: 0x6D4AFF
        case .twoFAS: 0xEC1C24
        case .aegis: 0x005E9D
        case .ente: 0xA75CFF
        case .bitwarden: 0x175DDC
        case .onePassword: 0x1A8CFF
        case .sekura: 0x2E7D6B
        case .guided: 0x8E8E93
        }
    }

    /// Como exportar no outro app.
    var howTo: String {
        switch self {
        case .google: "No celular: Google Authenticator → menu → Transferir contas → Exportar contas. Deixe o QR visível no Mac (espelhamento do iPhone) ou arraste uma foto do QR. Se forem vários QRs, leia um de cada vez."
        case .proton: "No Proton Authenticator: Ajustes → Exportar. Exporte sem senha (o backup com senha usa Argon2, que o Keyport não lê)."
        case .twoFAS: "No 2FAS: Ajustes → Backup → Exportar para arquivo. Com ou sem senha — se tiver, o Keyport pede aqui."
        case .aegis: "No Aegis: Ajustes → Importar e exportar → Exportar, formato Aegis (.json). Cifrado ou não — se tiver senha, o Keyport pede aqui."
        case .ente: "No Ente Auth: Ajustes → Dados → Exportar códigos → Texto simples (.txt)."
        case .bitwarden: "No Bitwarden: Ferramentas → Exportar cofre → .json (ou .json protegido por senha). Usuário, senha e URL vêm junto com o MFA."
        case .onePassword: "No 1Password para Mac: Arquivo → Exportar → escolha a conta → formato 1PUX. Usuário, senha e URL vêm junto com o MFA."
        case .sekura: "No Sekura: exporte o backup (.json). Com ou sem senha — se tiver, o Keyport pede aqui."
        case .guided: "Authy e Microsoft Authenticator não exportam. O recadastro guiado ajuda a refazer o 2FA serviço por serviço, com o progresso salvo."
        }
    }

    var fileTypes: [UTType] {
        switch self {
        case .proton, .aegis, .bitwarden, .sekura: [.json]
        case .twoFAS: [UTType(filenameExtension: "2fas") ?? .data, .json]
        case .ente: [.plainText, .text]
        case .onePassword: [UTType(filenameExtension: "1pux") ?? .data]
        case .google, .guided: []
        }
    }
}

/// Importar contas (Figma 06a): exportação do Google por QR, arquivos de outros apps e recadastro guiado.
struct ImportSheet: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @Query(sort: [SortDescriptor(\GroupRecord.order), SortDescriptor(\GroupRecord.createdAt)]) private var groups: [GroupRecord]
    let request: ImportRequest

    @State private var collector = ImportCollector()
    @State private var defaultGroupID: UUID?
    @State private var message: (text: String, isError: Bool)?
    @State private var scanning = false
    @State private var dropTargeted = false
    @State private var source = ImportSource.google
    @State private var lockedFile: (name: String, data: Data, format: ImportFormat)?
    @State private var filePassword = ""
    @State private var showGuide = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Importar contas").font(.title2.weight(.semibold))
            Text("1 · De onde?").font(.body.weight(.semibold)).foregroundStyle(DS.Label.secondary)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(ImportSource.allCases) { option in
                    let selected = option == source
                    HStack(spacing: 8) {
                        ServiceIcon(title: option.letter, color: Color(hex: option.color), size: 20)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(option.name)
                            Text(option.detail).font(.footnote).foregroundStyle(DS.Label.secondary)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(selected ? AnyShapeStyle(DS.Fill.selected) : AnyShapeStyle(DS.Fill.secondary), in: RoundedRectangle(cornerRadius: DS.Radius.m))
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.m).strokeBorder(selected ? DS.accent : .clear, lineWidth: 1.5))
                    .contentShape(Rectangle())
                    .onTapGesture { select(option) }
                    .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                }
            }

            switch source {
            case .google: googleSource
            case .guided: guidedSource
            default: fileSource
            }

            if !collector.items.isEmpty { review }

            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(collector.selectedCount == 1 ? "Importar 1 conta" : "Importar \(collector.selectedCount) contas", action: importSelected)
                    .keyboardShortcut(.defaultAction)
                    .disabled(collector.selectedCount == 0)
            }
        }
        .padding(24)
        .frame(width: 660)
        .onAppear {
            defaultGroupID = groups.first { $0.name == "Pessoal" }?.id ?? groups.first?.id
            ingest(request.payloads)
        }
        .onChange(of: defaultGroupID) { old, new in collector.changeDefaultGroup(from: old, to: new) }
        .sheet(isPresented: $showGuide) { GuidedMigrationSheet() }
    }

    private func select(_ option: ImportSource) {
        source = option
        lockedFile = nil
        filePassword = ""
        message = nil
    }

    /// Arquivos de outros apps (Figma 06a [1][2]): escolher ou arrastar; senha pedida só se o arquivo for cifrado.
    private var fileSource: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(source.howTo)
                .font(.callout).foregroundStyle(DS.Label.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Escolher arquivo…", action: openFile).buttonStyle(.borderedProminent).disabled(scanning)
                Text("ou arraste o arquivo aqui").font(.callout).foregroundStyle(DS.Label.tertiary)
                if scanning { ProgressView().controlSize(.small) }
                Spacer()
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(dropTargeted ? AnyShapeStyle(DS.Fill.selected) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: DS.Radius.m))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.m).strokeBorder(DS.separator, style: StrokeStyle(lineWidth: 1, dash: [5, 3])))
            .onDrop(of: [.fileURL], isTargeted: $dropTargeted, perform: handleFileDrop)

            if let locked = lockedFile {
                HStack {
                    Image(systemName: "lock.fill").foregroundStyle(DS.Label.secondary)
                    Text("“\(locked.name)” tem senha:")
                    SecureField("senha do backup do \(locked.format.rawValue)", text: $filePassword)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(unlockFile)
                    Button("Abrir", action: unlockFile).disabled(filePassword.isEmpty || scanning)
                }
                Text("A senha só é usada para abrir o arquivo; não fica guardada.").font(.footnote).foregroundStyle(DS.Label.tertiary)
            }
            if let message {
                Text(message.text).font(.callout).foregroundStyle(message.isError ? DS.Timer.danger : DS.Label.secondary)
            }
        }
    }

    private var guidedSource: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(source.howTo).font(.callout).foregroundStyle(DS.Label.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Abrir recadastro guiado…") { showGuide = true }.buttonStyle(.borderedProminent)
        }
    }

    private func openFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = source.fileTypes
        panel.allowsOtherFileTypes = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        readFile(url)
    }

    private func handleFileDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.canLoadObject(ofClass: URL.self) }) else { return false }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            Task { @MainActor in readFile(url) }
        }
        return true
    }

    private func readFile(_ url: URL) {
        guard let data = try? Data(contentsOf: url) else { message = ("Não consegui abrir “\(url.lastPathComponent)”.", true); return }
        lockedFile = nil
        filePassword = ""
        parse(data, name: url.lastPathComponent, password: nil)
    }

    private func unlockFile() {
        guard let locked = lockedFile, !filePassword.isEmpty else { return }
        parse(locked.data, name: locked.name, password: filePassword)
    }

    /// Lê fora do MainActor (o scrypt do Aegis leva alguns segundos).
    private func parse(_ data: Data, name: String, password: String?) {
        scanning = true
        message = nil
        Task {
            let outcome: Result<ImportResult, Error> = await Task.detached(priority: .userInitiated) {
                Result { try Importers.read(data, password: password) }
            }.value
            scanning = false
            switch outcome {
            case .success(let result):
                lockedFile = nil
                filePassword = ""
                let added = collector.ingest(result, defaultGroup: defaultGroupID) { secret in
                    services.library.findDuplicate(secret: secret).map { "\($0.title) (\($0.group?.name ?? "sem grupo"))" }
                }
                let skipped = result.skipped.isEmpty ? "" : " \(result.skipped.count) ignorada(s)."
                message = ("\(result.format.rawValue): \(added) conta(s) lida(s) de “\(name)”.\(skipped)", false)
            case .failure(ImportError.needsPassword(let format)):
                lockedFile = (name, data, format)
                message = nil
            case .failure(ImportError.wrongPassword):
                message = ("Senha errada (ou arquivo corrompido).", true)
            case .failure(let error):
                message = ("\(error)", true)
            }
        }
    }

    private var googleSource: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No celular: Google Authenticator → menu → Transferir contas → Exportar contas. Deixe o QR visível no Mac (espelhamento do iPhone) ou arraste uma foto do QR. Se forem vários QRs, leia um de cada vez.")
                .font(.callout).foregroundStyle(DS.Label.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Ler QR da tela", action: scanScreen).buttonStyle(.borderedProminent).disabled(scanning)
                Button("Abrir imagens…", action: openImages)
                if scanning { ProgressView().controlSize(.small) }
                Spacer()
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(dropTargeted ? AnyShapeStyle(DS.Fill.selected) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: DS.Radius.m))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.m).strokeBorder(DS.separator, style: StrokeStyle(lineWidth: 1, dash: [5, 3])))
            .onDrop(of: [.fileURL], isTargeted: $dropTargeted, perform: handleDrop)

            if let summary = collector.batchSummary {
                Label(summary + " · \(collector.items.count) conta(s)", systemImage: "checkmark")
                    .font(.callout)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DS.Status.successSoft, in: RoundedRectangle(cornerRadius: DS.Radius.m))
            }
            if let missing = collector.missingBatches {
                Label(missing, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(DS.Timer.warn)
            }
            if let message {
                Text(message.text).font(.callout).foregroundStyle(message.isError ? DS.Timer.danger : DS.Label.secondary)
                if message.text.contains("Gravação de Tela") {
                    Button("Abrir Ajustes de Gravação de Tela") { QRScanner.openScreenRecordingSettings() }
                }
            }
        }
    }

    private var review: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("2 · Revisar").font(.body.weight(.semibold)).foregroundStyle(DS.Label.secondary)
                Spacer()
                Picker("Importar para", selection: $defaultGroupID) {
                    ForEach(groups) { Text($0.name).tag(Optional($0.id)) }
                }
                .fixedSize()
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(collector.items.enumerated()), id: \.element.id) { index, item in
                        row(item).background(index.isMultiple(of: 2) ? AnyShapeStyle(.clear) : AnyShapeStyle(DS.Fill.secondary))
                    }
                }
            }
            .frame(maxHeight: 260)
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.m).strokeBorder(DS.separator, lineWidth: 0.5))
            if !collector.skipped.isEmpty {
                ForEach(collector.skipped, id: \.self) {
                    Label("Ignorada — \($0)", systemImage: "minus.circle").font(.callout).foregroundStyle(DS.Label.secondary)
                }
            }
            Text("Duplicadas (mesmo segredo de uma conta que já está no Keyport) vêm desmarcadas. O QR ou o arquivo original não são guardados.")
                .font(.subheadline).foregroundStyle(DS.Label.tertiary)
        }
    }

    private func row(_ item: ImportCollector.Item) -> some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(get: { item.include }, set: { collector.setInclude(item.id, $0) }))
                .toggleStyle(.checkbox).labelsHidden()
            let title = item.account.issuer ?? item.account.name
            ServiceIcon(title: title, color: IssuerCatalog.color(for: item.account.issuer ?? "") ?? GroupColor.gray.color, size: 20)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                if item.account.issuer != nil { Text(item.account.name).font(.footnote).foregroundStyle(DS.Label.secondary) }
            }
            .lineLimit(1)
            if item.hasCredentials {
                Image(systemName: "key.fill").font(.caption).foregroundStyle(DS.Label.tertiary)
                    .help("Vem com \([item.email.isEmpty ? nil : "usuário", item.password == nil ? nil : "senha", item.url.isEmpty ? nil : "URL"].compactMap { $0 }.joined(separator: ", "))")
            }
            Spacer()
            Picker("", selection: Binding(get: { item.groupID }, set: { collector.setGroup(item.id, $0) })) {
                ForEach(groups) { Text($0.name).tag(Optional($0.id)) }
            }
            .labelsHidden()
            .frame(width: 130)
            Text(item.duplicateOf.map { "Duplicada · \($0)" } ?? "Nova")
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .foregroundStyle(item.duplicateOf == nil ? DS.accent : DS.Timer.warn)
                .background(item.duplicateOf == nil ? AnyShapeStyle(DS.Fill.selected) : AnyShapeStyle(DS.Status.warningSoft), in: RoundedRectangle(cornerRadius: 4))
                .frame(maxWidth: 170, alignment: .trailing)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
    }

    // MARK: Leitura

    private func ingest(_ payloads: [String]) {
        guard !payloads.isEmpty else { return }
        var notes: [String] = []
        var errors = false
        for payload in payloads {
            let outcome = collector.ingest(payload, defaultGroup: defaultGroupID) { secret in
                services.library.findDuplicate(secret: secret).map { "\($0.title) (\($0.group?.name ?? "sem grupo"))" }
            }
            switch outcome {
            case .migration(let added, let batch, let total): notes.append("Lote \(batch) de \(total): \(added) conta(s).")
            case .single(let added): notes.append(added ? "1 conta lida." : "Essa conta já está na lista.")
            case .alreadyRead: notes.append("Esse QR já foi lido.")
            case .notMFA: notes.append("Um QR lido não é de MFA."); errors = true
            case .invalid(let m): notes.append(m); errors = true
            }
        }
        message = (notes.joined(separator: " "), errors)
    }

    private func scanScreen() {
        scanning = true
        Task {
            defer { scanning = false }
            do {
                let payloads = try await QRScanner.scanScreen()
                if payloads.isEmpty { message = ("Nenhum QR encontrado na tela. Deixe o QR inteiro visível e tente de novo.", true) }
                ingest(payloads)
            } catch {
                message = ("\(error)", true)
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
        guard !images.isEmpty else { message = ("Não consegui abrir a imagem.", true); return }
        scanning = true
        Task {
            let payloads = await QRScanner.scanInBackground(images)
            scanning = false
            if payloads.isEmpty { message = ("Nenhum QR encontrado na imagem.", true) }
            ingest(payloads)
        }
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

    private func importSelected() {
        var imported = 0
        var failures: [String] = []
        for item in collector.items where item.include {
            guard let group = groups.first(where: { $0.id == (item.groupID ?? defaultGroupID) }) else { continue }
            do {
                let record = try services.library.add(item.account, to: group)
                if !item.email.isEmpty || !item.url.isEmpty || !item.notes.isEmpty {
                    record.email = item.email
                    record.url = item.url
                    record.notes = item.notes
                    try? services.library.context.save()
                }
                if let password = item.password { try services.library.setPassword(password, for: record) }
                imported += 1
            } catch {
                failures.append(item.account.issuer ?? item.account.name)
            }
        }
        if failures.isEmpty {
            services.show(message: imported == 1 ? "1 conta importada" : "\(imported) contas importadas", systemImage: "checkmark.circle")
            dismiss()
        } else {
            message = ("Falharam: \(failures.joined(separator: ", ")). As outras \(imported) foram importadas.", true)
        }
    }
}
