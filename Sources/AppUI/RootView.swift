import DesignSystem
import SwiftData
import SwiftUI
import Vault

/// Item selecionado na barra lateral.
public enum SidebarSelection: Hashable, Sendable {
    case all
    case favorites
    case archived
    case group(UUID)

    /// A conta aparece nesta seção da barra lateral?
    func contains(_ record: AccountRecord) -> Bool {
        switch self {
        case .all: !record.archived
        case .favorites: record.isFavorite && !record.archived
        case .archived: record.archived
        case .group(let id): !record.archived && record.group?.id == id
        }
    }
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
    @Environment(\.openWindow) private var openWindow
    @Query(sort: [SortDescriptor(\GroupRecord.order), SortDescriptor(\GroupRecord.createdAt)]) private var groups: [GroupRecord]
    @Query private var accounts: [AccountRecord]
    @State private var selection: SidebarSelection? = .all
    @State private var showAdd = false
    @State private var groupEditor: GroupEditorTarget?
    @State private var importRequest: ImportRequest?
    @State private var selectedAccountID: UUID?
    @State private var search = ""
    @State private var showInspector = true

    private var selectedGroup: GroupRecord? {
        if case .group(let id) = selection { return groups.first { $0.id == id } }
        return nil
    }

    private var visibleCount: Int {
        accounts.filter { (selection ?? .all).contains($0) }.count
    }

    private var title: String {
        switch selection ?? .all {
        case .all: "Todas as contas"
        case .favorites: "Favoritos"
        case .archived: "Arquivadas"
        case .group: selectedGroup?.name ?? "Grupo"
        }
    }

    var body: some View {
        NavigationSplitView {
            SidebarView(selection: $selection, groupEditor: $groupEditor)
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
        } detail: {
            AccountListView(selection: selection ?? .all, search: search, selectedAccountID: $selectedAccountID, onAdd: { showAdd = true })
                .navigationTitle(title)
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
                .searchable(text: $search, placement: .toolbar, prompt: "Buscar")
                .inspector(isPresented: $showInspector) {
                    InspectorView(accountID: selectedAccountID)
                        .inspectorColumnWidth(min: 300, ideal: 350, max: 440)
                        .toolbar {
                            ToolbarItem {
                                Button { showInspector.toggle() } label: { Label("Detalhes", systemImage: "sidebar.right") }
                                    .keyboardShortcut("i", modifiers: [.command, .option])
                                    .help("Mostrar/ocultar detalhes (⌥⌘I)")
                            }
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
        .background(WindowAccessor { window in
            services.mainWindow = window
            window.sharingType = AppSettings.flag(AppSettings.hideFromCapture) ? .none : .readOnly
        })
        .overlay {
            if services.isLocked { LockScreenView().transition(.opacity) }
        }
        .onChange(of: services.isLocked) {
            // Bloqueou: fecha sheets abertas para não deixar nada por cima da tela de bloqueio.
            if services.isLocked { showAdd = false; importRequest = nil; groupEditor = nil }
        }
        .onChange(of: services.pendingSelection) {
            if let id = services.pendingSelection {
                selection = .all
                selectedAccountID = id
                showInspector = true
                services.pendingSelection = nil
            }
        }
        .onChange(of: services.pendingAddAccount) {
            if services.pendingAddAccount { showAdd = true; services.pendingAddAccount = false }
        }
        .onAppear {
            // Mesmo sem o ícone da barra de menu, o atalho global e o “Abrir Keyport” funcionam.
            if services.windowOpener == nil { services.windowOpener = { openWindow(id: "main") } }
            services.applyHotKeys()
            if services.pendingAddAccount { showAdd = true; services.pendingAddAccount = false }
            if let id = services.pendingSelection { selectedAccountID = id; services.pendingSelection = nil }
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

extension SidebarSelection {
    var isGroup: Bool { if case .group = self { true } else { false } }
}
