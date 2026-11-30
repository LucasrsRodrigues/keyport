import DesignSystem
import SwiftData
import SwiftUI
import Vault

/// Barra lateral (Figma 01, Sidebar): biblioteca + grupos com cor, ícone e contagem.
struct SidebarView: View {
    @Environment(AppServices.self) private var services
    @Binding var selection: SidebarSelection?
    @Binding var groupEditor: GroupEditorTarget?
    @Query(sort: [SortDescriptor(\GroupRecord.order), SortDescriptor(\GroupRecord.createdAt)]) private var groups: [GroupRecord]
    @Query private var accounts: [AccountRecord]

    private func count(_ section: SidebarSelection) -> Int {
        accounts.filter { section.contains($0) }.count
    }

    /// Soltar contas arrastadas da lista num grupo move as contas (Figma 01 [7]).
    private func drop(_ ids: [String], on group: GroupRecord) -> Bool {
        let moving = accounts.filter { ids.contains($0.id.uuidString) }
        for record in moving { services.library.move(record, to: group) }
        if !moving.isEmpty {
            services.show(message: moving.count == 1 ? "\(moving[0].title) movida para \(group.name)" : "\(moving.count) contas movidas para \(group.name)",
                          systemImage: "folder")
        }
        return !moving.isEmpty
    }

    var body: some View {
        List(selection: $selection) {
            Section("Biblioteca") {
                Label("Todas as contas", systemImage: "shield")
                    .badge(count(.all))
                    .tag(SidebarSelection.all)
                Label {
                    Text("Favoritos")
                } icon: {
                    Image(systemName: "star").foregroundStyle(DS.Timer.warn)
                }
                .badge(count(.favorites))
                .tag(SidebarSelection.favorites)
            }
            Section("Grupos") {
                ForEach(groups) { group in
                    Label {
                        Text(group.name)
                    } icon: {
                        Image(systemName: group.iconName)
                            .foregroundStyle(GroupColor.named(group.colorName).color)
                    }
                    .badge(count(.group(group.id)))
                    .tag(SidebarSelection.group(group.id))
                    .dropDestination(for: String.self) { ids, _ in drop(ids, on: group) }
                    .contextMenu {
                        Button("Editar grupo…") { groupEditor = .edit(group.id) }
                    }
                }
                .onMove(perform: move)
            }
            Section("Outros") {
                Label("Arquivadas", systemImage: "archivebox")
                    .badge(count(.archived))
                    .tag(SidebarSelection.archived)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                healthItem
                newGroupButton
            }
        }
    }

    /// Saúde do cofre fixa no rodapé (Figma 11 [1]): badge com o nº de alertas, some quando zera.
    private var healthItem: some View {
        let _ = accounts.count
        let count = services.health().count
        let selected = selection == .health
        return Button { selection = .health } label: {
            HStack(spacing: 6) {
                Image(systemName: "waveform.path.ecg").foregroundStyle(count > 0 ? DS.Timer.danger : DS.Timer.ok).frame(width: 18)
                Text("Saúde do cofre").foregroundStyle(DS.Label.primary)
                Spacer()
                if count > 0 { Text("\(count)").font(.callout.monospacedDigit()).foregroundStyle(DS.Label.secondary) }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(selected ? AnyShapeStyle(DS.Fill.selected) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("h", modifiers: [.command, .shift])
        .help("Saúde do cofre (⇧⌘H)")
        .padding(.horizontal, 10)
        .padding(.top, 6)
    }

    private var newGroupButton: some View {
            Button {
                groupEditor = .new
            } label: {
                Label("Novo grupo", systemImage: "plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .foregroundStyle(DS.Label.secondary)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
    }

    private func move(from source: IndexSet, to destination: Int) {
        var ordered = groups
        ordered.move(fromOffsets: source, toOffset: destination)
        for (index, group) in ordered.enumerated() { group.order = index }
        try? services.library.context.save()
    }
}
