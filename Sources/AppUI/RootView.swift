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
    /// Saúde do cofre (Figma 11).
    case health

    /// A conta aparece nesta seção da barra lateral?
    func contains(_ record: AccountRecord) -> Bool {
        switch self {
        case .all: !record.archived
        case .favorites: record.isFavorite && !record.archived
        case .archived: record.archived
        case .group(let id): !record.archived && record.group?.id == id
        case .health: false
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
    @State private var addPayloads: [String] = []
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
        case .health: "Saúde do cofre"
        }
    }

    private var subtitle: String {
        if selection == .health {
            let health = services.health()
            if health.isHealthy { return "Tudo certo" }
            return (health.count == 1 ? "1 alerta" : "\(health.count) alertas") + (health.important > 0 ? " · \(health.important) importante\(health.important == 1 ? "" : "s")" : "")
        }
        return visibleCount == 1 ? "1 conta" : "\(visibleCount) contas"
    }

    var body: some View {
        NavigationSplitView {
            SidebarView(selection: $selection, groupEditor: $groupEditor)
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
        } detail: {
            Group {
                if selection == .health {
                    HealthView(onShow: { id in
                        selection = .all
                        selectedAccountID = id
                        showInspector = true
                    })
                } else {
                    AccountListView(selection: selection ?? .all, search: search, selectedAccountID: $selectedAccountID, onAdd: { showAdd = true })
                }
            }
                .navigationTitle(title)
                .navigationSubtitle(subtitle)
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
                .safeAreaInset(edge: .top, spacing: 0) {
                    if let offer = services.clipboardOffer, !services.isLocked { clipboardBanner(offer) }
                }
                .animation(.easeOut(duration: 0.16), value: services.clipboardOffer)
                .inspector(isPresented: Binding(get: { showInspector && selection != .health }, set: { showInspector = $0 })) {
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
                selectedAccountID = record.id
            }, onImport: { payloads in
                // Fecha “Adicionar” e abre a importação com os QRs já lidos.
                showAdd = false
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    importRequest = ImportRequest(payloads: payloads)
                }
            }, initialPayloads: addPayloads)
            .onDisappear { addPayloads = [] }
        }
        .sheet(item: Binding(get: { services.transferQR }, set: { services.transferQR = $0 })) { transfer in
            TransferQRSheet(transfer: transfer)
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
            if services.isLocked { showAdd = false; importRequest = nil; groupEditor = nil; services.transferQR = nil; services.clipboardOffer = nil }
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

extension RootView {
    /// “Adicionar conta copiada?” (Figma 03 [3]): slide-down 160 ms.
    func clipboardBanner(_ offer: ClipboardOffer) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "qrcode.viewfinder").foregroundStyle(DS.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(offer.isMigration ? "Importar contas copiadas?" : "Adicionar conta copiada?").font(.callout.weight(.semibold))
                Text(offer.summary).font(.subheadline).foregroundStyle(DS.Label.secondary).lineLimit(1)
            }
            Spacer()
            Button("Ignorar") { services.clipboardOffer = nil }
            Button(offer.isMigration ? "Importar…" : "Adicionar…") { accept(offer) }.buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(DS.Fill.selected)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    func accept(_ offer: ClipboardOffer) {
        services.clipboardOffer = nil
        if offer.isMigration {
            importRequest = ImportRequest(payloads: offer.payloads.filter { $0.lowercased().hasPrefix("otpauth-migration://") })
        } else {
            addPayloads = offer.payloads
            showAdd = true
        }
    }
}

extension SidebarSelection {
    var isGroup: Bool { if case .group = self { true } else { false } }
}
