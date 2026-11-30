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

    private func count(_ group: GroupRecord?) -> Int {
        accounts.filter { !$0.archived && (group == nil || $0.group?.id == group?.id) }.count
    }

    var body: some View {
        List(selection: $selection) {
            Section("Biblioteca") {
                Label("Todas as contas", systemImage: "shield")
                    .badge(count(nil))
                    .tag(SidebarSelection.all)
            }
            Section("Grupos") {
                ForEach(groups) { group in
                    Label {
                        Text(group.name)
                    } icon: {
                        Image(systemName: group.iconName)
                            .foregroundStyle(GroupColor.named(group.colorName).color)
                    }
                    .badge(count(group))
                    .tag(SidebarSelection.group(group.id))
                    .contextMenu {
                        Button("Editar grupo…") { groupEditor = .edit(group.id) }
                    }
                }
                .onMove(perform: move)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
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
    }

    private func move(from source: IndexSet, to destination: Int) {
        var ordered = groups
        ordered.move(fromOffsets: source, toOffset: destination)
        for (index, group) in ordered.enumerated() { group.order = index }
        try? services.library.context.save()
    }
}
