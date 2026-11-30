import DesignSystem
import SwiftData
import SwiftUI
import Vault

/// Novo grupo / editar grupo — Onda 1: nome, cor e ícone (Figma 04). Proteção e visibilidade na Onda 5.
struct GroupEditorSheet: View {
    @Environment(AppServices.self) private var services
    @Environment(\.dismiss) private var dismiss
    @Query(sort: [SortDescriptor(\GroupRecord.order), SortDescriptor(\GroupRecord.createdAt)]) private var groups: [GroupRecord]
    let target: GroupEditorTarget
    /// Chamado ao fechar; recebe o id do grupo excluído, se houver.
    let onDone: (UUID?) -> Void

    @State private var name = ""
    @State private var color = GroupColor.blue
    @State private var icon = "folder"
    @State private var showInMenuBar = true
    @State private var showInSpotlight = true
    @State private var protection = GroupProtection.none
    @State private var blur = false
    @State private var validityOn = false
    @State private var validityDays = 90
    @State private var exporting = false
    @State private var confirmDelete = false
    @State private var moveTo: UUID?
    @State private var error: String?

    private var editing: GroupRecord? {
        if case .edit(let id) = target { return groups.first { $0.id == id } }
        return nil
    }

    private var others: [GroupRecord] { groups.filter { $0.id != editing?.id } }
    private var accountCount: Int { editing?.activeAccounts.count ?? 0 }
    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(editing == nil ? "Novo grupo" : "Grupo “\(editing?.name ?? "")”").font(.title2.weight(.semibold))

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 14) {
                GridRow {
                    Text("Nome").foregroundStyle(DS.Label.secondary).gridColumnAlignment(.trailing)
                    TextField("", text: $name, prompt: Text("Empresa, Pessoal, Clientes…")).textFieldStyle(.roundedBorder)
                }
                GridRow {
                    Text("Cor").foregroundStyle(DS.Label.secondary)
                    HStack(spacing: 10) {
                        ForEach(GroupColor.allCases) { option in
                            Circle()
                                .fill(option.color)
                                .frame(width: 18, height: 18)
                                .overlay(Circle().strokeBorder(DS.Label.primary, lineWidth: option == color ? 2 : 0).padding(-3))
                                .onTapGesture { color = option }
                                .accessibilityLabel(option.displayName)
                                .accessibilityAddTraits(option == color ? .isSelected : [])
                        }
                    }
                }
                GridRow(alignment: .top) {
                    Text("Ícone").foregroundStyle(DS.Label.secondary)
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 6), count: 8), alignment: .leading, spacing: 6) {
                        ForEach(GroupIcon.all, id: \.self) { symbol in
                            Image(systemName: symbol)
                                .frame(width: 30, height: 28)
                                .foregroundStyle(symbol == icon ? color.color : DS.Label.secondary)
                                .background(symbol == icon ? AnyShapeStyle(DS.Fill.selected) : AnyShapeStyle(DS.Fill.secondary),
                                            in: RoundedRectangle(cornerRadius: 6))
                                .onTapGesture { icon = symbol }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Picker("Proteção", selection: $protection) {
                    Text("Nenhuma").tag(GroupProtection.none)
                    Text("1x por sessão").tag(GroupProtection.oncePerSession)
                    Text("Touch ID a cada cópia").tag(GroupProtection.everyCopy)
                }
                .pickerStyle(.segmented)
                Text(protectionHint)
                    .font(.subheadline).foregroundStyle(DS.Label.secondary)
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.15), value: protection)
            }

            Toggle(isOn: $blur) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Esconder códigos até passar o mouse")
                    Text("Útil ao compartilhar a tela com o cliente.").font(.subheadline).foregroundStyle(DS.Label.secondary)
                }
            }
            .toggleStyle(.switch)

            Toggle(isOn: $showInMenuBar) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Mostrar na barra de menu")
                    Text("Aparece no launcher (\(AppSettings.launcherShortcut)). Desligue para grupos que não devem surgir ao compartilhar a tela.")
                        .font(.subheadline).foregroundStyle(DS.Label.secondary)
                }
            }
            .toggleStyle(.switch)

            Toggle(isOn: $showInSpotlight) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Mostrar no Spotlight (⌘ Espaço)")
                    Text("Indexa só serviço e grupo. Desligado = removido do índice na hora.").font(.subheadline).foregroundStyle(DS.Label.secondary)
                }
            }
            .toggleStyle(.switch)

            // Validade padrão (Figma 04 [5]): novas contas recebem hoje + N dias.
            Toggle(isOn: $validityOn) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text("Validade padrão para novas contas")
                        if validityOn {
                            Picker("", selection: $validityDays) {
                                Text("30 dias").tag(30); Text("60 dias").tag(60); Text("90 dias").tag(90)
                                Text("180 dias").tag(180); Text("1 ano").tag(365)
                            }
                            .labelsHidden()
                            .fixedSize()
                        }
                    }
                    Text(validityOn ? "Contas novas vencem em \(validityDays) dias · avisa 7 dias antes e sugere arquivar." : "Para grupos de contas de teste de clientes.")
                        .font(.subheadline).foregroundStyle(DS.Label.secondary)
                }
            }
            .toggleStyle(.switch)

            if let error { Text(error).font(.callout).foregroundStyle(DS.Timer.danger) }

            HStack {
                if editing != nil {
                    Button("Exportar grupo (cifrado)…") { exporting = true }
                    Button("Excluir grupo", role: .destructive) { confirmDelete = true }
                        .foregroundStyle(DS.Timer.danger)
                        .disabled(groups.count <= 1)
                        .help(groups.count <= 1 ? "É preciso ter pelo menos um grupo" : "")
                }
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(editing == nil ? "Criar" : "Concluído", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmed.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 500)
        .onAppear(perform: load)
        .sheet(isPresented: $confirmDelete) { deleteSheet }
        .sheet(isPresented: $exporting) {
            BackupPasswordSheet(mode: .export(group: editing))
        }
    }

    /// Excluir com contas: escolher o grupo de destino (nunca apaga contas junto).
    private var deleteSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Excluir “\(editing?.name ?? "")”?").font(.headline)
            if accountCount > 0 {
                Text("As \(accountCount) conta(s) deste grupo serão movidas para:")
                Picker("Mover para", selection: $moveTo) {
                    ForEach(others) { Text($0.name).tag(Optional($0.id)) }
                }
                .labelsHidden()
            } else {
                Text("O grupo está vazio.")
            }
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { confirmDelete = false }.keyboardShortcut(.cancelAction)
                Button("Excluir grupo", role: .destructive, action: delete).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 360)
        .onAppear { moveTo = others.first?.id }
    }

    private func load() {
        guard let group = editing else { return }
        name = group.name
        color = GroupColor.named(group.colorName)
        icon = group.iconName
        showInMenuBar = group.showInMenuBar
        protection = GroupProtection(rawValue: group.protection) ?? .none
        blur = group.blurCodesUntilHover
        showInSpotlight = group.showInSpotlight
        validityOn = group.defaultValidityDays > 0
        if group.defaultValidityDays > 0 { validityDays = group.defaultValidityDays }
    }

    private var protectionHint: String {
        switch protection {
        case .none: "Os códigos aparecem e copiam direto."
        case .oncePerSession: "Pede Touch ID uma vez; depois fica liberado até o Keyport bloquear."
        case .everyCopy: "Copiar código, e-mail ou senha deste grupo sempre pede Touch ID — inclusive pelo launcher."
        }
    }

    private func save() {
        // Mudar a proteção de um grupo existente exige Touch ID (Figma 04 [1]).
        if let group = editing, group.protection != protection.rawValue {
            Task {
                guard await services.authenticator.authenticate(reason: "mudar a proteção do grupo \(group.name)") else {
                    error = "A proteção não mudou: Touch ID cancelado."
                    return
                }
                commit()
            }
            return
        }
        commit()
    }

    private func commit() {
        if let group = editing {
            group.protection = protection.rawValue
            group.blurCodesUntilHover = blur
            group.showInSpotlight = showInSpotlight
            group.defaultValidityDays = validityOn ? validityDays : 0
            group.name = trimmed
            group.colorName = color.rawValue
            group.iconName = icon
            group.showInMenuBar = showInMenuBar
            try? services.library.context.save()
        } else {
            let group = services.library.addGroup(name: trimmed, colorName: color.rawValue, iconName: icon)
            group.showInMenuBar = showInMenuBar
            group.protection = protection.rawValue
            group.blurCodesUntilHover = blur
            group.showInSpotlight = showInSpotlight
            group.defaultValidityDays = validityOn ? validityDays : 0
            try? services.library.context.save()
        }
        onDone(nil)
        dismiss()
    }

    private func delete() {
        guard let group = editing else { return }
        let id = group.id
        do {
            try services.library.deleteGroup(group, moveTo: others.first { $0.id == moveTo })
            confirmDelete = false
            onDone(id)
            dismiss()
        } catch {
            confirmDelete = false
            self.error = "\(error)"
        }
    }
}
