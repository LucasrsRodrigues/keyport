import DesignSystem
import SwiftData
import SwiftUI
import Vault

/// Item selecionado na barra lateral.
public enum SidebarSelection: Hashable, Sendable {
    case all
    case group(UUID)
}

/// Sheet de grupo: novo ou edição de um existente.
enum GroupEditorTarget: Identifiable, Hashable {
    case new
    case edit(UUID)
    var id: String {
        switch self {
        case .new: "new"
        case .edit(let id): id.uuidString
        }
    }
}

/// Janela principal (Figma 01): sidebar de grupos + lista de contas. O inspector chega na Onda 3.
struct RootView: View {
    @Environment(AppServices.self) private var services
    @Query(sort: [SortDescriptor(\GroupRecord.order), SortDescriptor(\GroupRecord.createdAt)]) private var groups: [GroupRecord]
    @Query private var accounts: [AccountRecord]
    @State private var selection: SidebarSelection? = .all
    @State private var showAdd = false
    @State private var groupEditor: GroupEditorTarget?
    @State private var importRequest: ImportRequest?

    private var selectedGroup: GroupRecord? {
        if case .group(let id) = selection { return groups.first { $0.id == id } }
        return nil
    }

    private var visibleCount: Int {
        accounts.filter { !$0.archived && (selectedGroup == nil || $0.group?.id == selectedGroup?.id) }.count
    }

    var body: some View {
        NavigationSplitView {
            SidebarView(selection: $selection, groupEditor: $groupEditor)
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
        } detail: {
            AccountListView(selection: selection ?? .all, onAdd: { showAdd = true })
                .navigationTitle(selectedGroup?.name ?? "Todas as contas")
                .navigationSubtitle(visibleCount == 1 ? "1 conta" : "\(visibleCount) contas")
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button { importRequest = ImportRequest() } label: { Label("Importar", systemImage: "square.and.arrow.down") }
                            .keyboardShortcut("i", modifiers: [.command, .shift])
                            .help("Importar contas de outro app (⇧⌘I)")
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button { showAdd = true } label: { Label("Adicionar conta", systemImage: "plus") }
                            .keyboardShortcut("n", modifiers: .command)
                            .help("Adicionar conta (⌘N)")
                    }
                }
        }
        .sheet(isPresented: $showAdd) {
            AddAccountSheet(preferredGroupID: selectedGroup?.id, onAdded: { record in
                if let id = record.group?.id, selection != .all { selection = .group(id) }
            }, onImport: { payloads in
                // Fecha “Adicionar” e abre a importação com os QRs já lidos.
                showAdd = false
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    importRequest = ImportRequest(payloads: payloads)
                }
            })
        }
        .sheet(item: $importRequest) { request in
            ImportSheet(request: request)
        }
        .sheet(item: $groupEditor) { target in
            GroupEditorSheet(target: target) { deletedID in
                if deletedID != nil { selection = .all }
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = services.toast {
                ToastView(systemImage: toast.systemImage, message: toast.message, detail: toast.detail)
                    .padding(.bottom, 40)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .id(toast.id)
            }
        }
    }
}
