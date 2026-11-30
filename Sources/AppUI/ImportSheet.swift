import AppKit
import DesignSystem
import OTPKit
import SwiftData
import SwiftUI
import Vault

/// Pedido para abrir a importação, com QRs já lidos (por exemplo, vindos de “Adicionar conta”).
struct ImportRequest: Identifiable {
    let id = UUID()
    var payloads: [String] = []
}

/// Importar contas (Figma 06a). Nesta versão só a exportação do Google; as outras origens aparecem como “em breve”.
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

    private let sources: [(name: String, detail: String, letter: String, color: UInt32, ready: Bool)] = [
        ("Google Authenticator", "QR de exportação", "G", 0x4285F4, true),
        ("Proton Authenticator", "em breve", "P", 0x6D4AFF, false),
        ("2FAS", "em breve", "2", 0xEC1C24, false),
        ("Aegis", "em breve", "A", 0x005E9D, false),
        ("Ente Auth", "em breve", "E", 0xA75CFF, false),
        ("Bitwarden", "em breve", "B", 0x175DDC, false),
        ("1Password", "em breve", "1", 0x1A8CFF, false),
        ("Authy / Microsoft", "recadastro guiado · em breve", "!", 0x8E8E93, false),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Importar contas").font(.title2.weight(.semibold))
            Text("1 · De onde?").font(.body.weight(.semibold)).foregroundStyle(DS.Label.secondary)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(sources, id: \.name) { source in
                    HStack(spacing: 8) {
                        ServiceIcon(title: source.letter, color: Color(hex: source.color), size: 20)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(source.name)
                            Text(source.detail).font(.footnote).foregroundStyle(DS.Label.secondary)
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(source.ready ? AnyShapeStyle(DS.Fill.selected) : AnyShapeStyle(DS.Fill.secondary), in: RoundedRectangle(cornerRadius: DS.Radius.m))
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.m).strokeBorder(source.ready ? DS.accent : .clear, lineWidth: 1.5))
                    .opacity(source.ready ? 1 : 0.55)
                }
            }

            googleSource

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
            Text("Duplicadas (mesmo segredo de uma conta que já está no Keyport) vêm desmarcadas. O QR não é guardado.")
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
                try services.library.add(item.account, to: group)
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
