import QuickLook
import SwiftUI

struct ContentView: View {
    @ObservedObject var model: AppModel
    @EnvironmentObject private var contextState: ContextsModel
    @State private var showingNewContext = false

    var body: some View {
        NavigationSplitView {
            Sidebar(model: model, activity: model.activity, onAddWorkspace: pickWorkspace) {
                showingNewContext = true
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 360)
        } detail: {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.canvas)
        }
        .frame(minWidth: 1000, minHeight: 680)
        .tint(Theme.accent)
        .foregroundStyle(Theme.text)
        .containerBackground(Theme.canvas, for: .window)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    model.goBack()
                } label: {
                    Image(systemName: "chevron.backward")
                }
                .disabled(!model.canGoBack)
                .keyboardShortcut("[", modifiers: .command)
                .help(model.t(.back))
                Button {
                    model.goForward()
                } label: {
                    Image(systemName: "chevron.forward")
                }
                .disabled(!model.canGoForward)
                .keyboardShortcut("]", modifiers: .command)
                .help(model.t(.forward))
            }
            if showsViews {
                ToolbarItem(placement: .principal) {
                    PillSwitcher(options: AppView.shown, selection: $model.currentView,
                                 accessibilityTitle: { $0.title(model.language) }) { view in
                        Label(view.title(model.language), systemImage: view.systemImage)
                    }
                }
            }
        }
        .sheet(isPresented: $showingNewContext) {
            NewContextSheet(kinds: contextState.kinds, language: model.language) { kindID, title in
                Task { await model.createContext(kindID: kindID, title: title) }
            }
        }
        .alert(model.t(.somethingWentWrong), isPresented: Binding(
            get: { model.actionError != nil },
            set: { if !$0 { model.actionError = nil } }
        )) {
            Button(model.t(.ok)) {}
        } message: {
            Text(model.say(model.actionError ?? ""))
        }
        .task {
            await model.start()
            await IntentRuntime.shared.refreshIndex()
        }
        .background(FocusResign())
        .overlay(alignment: .bottom) {
            MutationFeedbackToast(feedback: model.mutationFeedback, language: model.language)
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch model.sidebarSelection {
        case .context(let id):
            StructureBrowser(model: model, selection: .context(id), onOpenFile: openFile)
        case .collection(let id):
            StructureBrowser(model: model, selection: .collection(id), onOpenFile: openFile)
        case .asset(let id):
            if let node = model.index.byID[id] {
                AssetInspector(model: model, asset: node)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView(model.t(.contextNotFound), systemImage: "doc")
            }
        case .workspace(let id):
            if let workspace = model.workspaces.first(where: { $0.id == id }) {
                WorkspaceView(model: model, workspace: workspace)
                    .id(workspace.id)
            } else {
                WelcomeView(model: model, onAddWorkspace: pickWorkspace)
            }
        case nil:
            WelcomeView(model: model, onAddWorkspace: pickWorkspace)
        }
    }

    private var showsViews: Bool {
        switch model.sidebarSelection {
        case .workspace, .context, .collection: return true
        case .asset, nil: return false
        }
    }

    private func openFile(_ node: FileNode) {
        guard !node.isMissing else { return }
        if !NSWorkspace.shared.open(node.url) {
            model.actionError = "openFailed|\(node.name)"
        }
    }

    private func pickWorkspace() {
        let panel = NSOpenPanel()
        panel.title = model.t(.addWorkspacePanel)
        panel.message = model.t(.addWorkspaceMessage)
        panel.prompt = model.t(.addPanelButton)
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.resolvesAliases = true
        panel.treatsFilePackagesAsDirectories = true

        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        Task {
            for url in urls { await model.addWorkspace(url) }
        }
    }
}

// MARK: - Sidebar

private struct Sidebar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var activity: Activity
    @EnvironmentObject private var contextState: ContextsModel
    @EnvironmentObject private var collectionState: CollectionsModel
    let onAddWorkspace: () -> Void
    let onNewContext: () -> Void
    @Environment(\.openWindow) private var openWindow

    @State private var renaming: Workspace?
    @State private var newName = ""
    @State private var removing: Workspace?
    @State private var editingSet: CollectionItem?
    @State private var childContextParent: String?
    @State private var relatingSet: String?
    @State private var relatingFile: RowTarget?
    @State private var addingContexts: [String]?
    @State private var setForNewContext: String?
    @State private var iconOwner: IconOwner?
    @State private var deletingSet: CollectionItem?
    @State private var deletingContext: ContextItem?

    var body: some View {
        List(selection: $model.sidebarSelection) {
            Section {
                if model.workspaces.isEmpty {
                    Text(model.t(.noWorkspaces))
                        .foregroundStyle(.secondary)
                }
                ForEach(model.workspaces) { workspace in
                    WorkspaceRow(
                        workspace: workspace,
                        isActive: model.sidebarSelection == .workspace(workspace.id),
                        status: activity.scanStatus[workspace.id],
                        isSyncing: activity.syncing.contains(workspace.id),
                        error: model.workspaceErrors[workspace.id],
                        language: model.language
                    )
                    .siriEntity(WorkspaceEntity.self, id: workspace.id)
                    .tag(SidebarSelection.workspace(workspace.id))
                    .contextMenu {
                        Button(model.t(.rescan)) { Task { await model.rescan(workspace.id) } }
                        Button(model.t(.renameWorkspace)) {
                            newName = workspace.name
                            renaming = workspace
                        }
                        Button(model.t(.showInFinder)) {
                            NSWorkspace.shared.activateFileViewerSelecting([workspace.url])
                        }
                        Divider()
                        Button(model.t(.removeWorkspace), role: .destructive) { removing = workspace }
                    }
                }
            } header: {
                SectionHeader(title: model.t(.workspaces), addHelp: model.t(.addWorkspace), onAdd: onAddWorkspace)
            }

            Section {
                let branches = model.structureBranches(
                    contexts: contextState.contexts,
                    collections: collectionState.collections,
                    members: collectionState.members
                )
                if branches.isEmpty {
                    Text(model.t(.noContexts))
                        .foregroundStyle(.secondary)
                }
                OutlineGroup(branches, children: \.children) { branch in
                    structureRow(branch)
                        .tag(branch.selection)
                        .contextMenu { structureMenu(branch) }
                }
            } header: {
                HStack {
                    Text(model.t(.setsAndContexts))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer()
                    Menu {
                        Button(model.t(.newSet)) {
                            editingSet = CollectionItem(id: "", name: "", description: "", parentID: nil)
                        }
                        .accessibilityIdentifier("new-set")
                        Button(model.t(.newContext), action: onNewContext)
                            .accessibilityIdentifier("new-context")
                    } label: {
                        Image(systemName: "plus")
                    }
                    .menuStyle(.borderlessButton)
                    .frame(width: 16)
                    .help(model.t(.newSet))
                    .accessibilityIdentifier("new-structure")
                }
            }
        }
        .nativeSelectionAppearance(selection: model.sidebarSelection)
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 9) {
                IdentityMark(size: 28)
                Text("contextera").font(.system(size: 14, weight: .medium)).tracking(0.4)
                    .foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 16)
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                openWindow(id: "definitions")
            } label: {
                Label(model.t(.definitions), systemImage: "slider.horizontal.3")
                    .font(.callout)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("definitions")
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .alert(model.t(.renameWorkspaceTitle), isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField(model.t(.name), text: $newName)
            Button(model.t(.rename)) {
                if let renaming { Task { await model.renameWorkspace(renaming.id, to: newName) } }
            }
            Button(model.t(.cancel), role: .cancel) {}
        }
        .sheet(item: $editingSet) { draft in
            CollectionEditorSheet(
                model: model,
                existing: draft.id.isEmpty ? nil : draft,
                parentID: draft.parentID
            )
        }
        .sheet(isPresented: Binding(get: { childContextParent != nil }, set: { if !$0 { childContextParent = nil } })) {
            NewContextSheet(kinds: contextState.kinds, language: model.language) { kindID, title in
                let parent = childContextParent
                Task { await model.createContext(kindID: kindID, title: title, parentID: parent) }
            }
        }
        .sheet(isPresented: Binding(get: { relatingSet != nil }, set: { if !$0 { relatingSet = nil } })) {
            if let relatingSet {
                RelateCollectionSheet(model: model, sourceID: relatingSet)
            }
        }
        .sheet(isPresented: Binding(get: { setForNewContext != nil }, set: { if !$0 { setForNewContext = nil } })) {
            NewContextSheet(kinds: contextState.kinds, language: model.language) { kindID, title in
                let setID = setForNewContext
                Task {
                    if let created = await model.createContext(kindID: kindID, title: title, select: false), let setID {
                        await model.addToCollection(setID, contexts: [created.id])
                        model.sidebarSelection = .context(created.id)
                    }
                }
            }
        }
        .sheet(isPresented: Binding(get: { addingContexts != nil }, set: { if !$0 { addingContexts = nil } })) {
            AddToCollectionSheet(model: model, assetIDs: [], contextIDs: addingContexts ?? [])
        }
        .sheet(item: $iconOwner) { owner in
            IconPickerSheet(model: model, owner: owner)
        }
        .sheet(item: $relatingFile) { target in
            RelateFileSheet(model: model, sourceID: target.id)
        }
        .confirmationDialog(
            deletingSet.map { String(format: model.t(.deleteSetTitle), $0.name) } ?? "",
            isPresented: Binding(get: { deletingSet != nil }, set: { if !$0 { deletingSet = nil } })
        ) {
            Button(model.t(.delete), role: .destructive) {
                if let deletingSet { Task { await model.deleteCollection(deletingSet.id) } }
            }
        } message: {
            Text(model.t(.deleteSetMessage))
        }
        .confirmationDialog(
            deletingContext.map { String(format: model.t(.deleteNamed), $0.title) } ?? "",
            isPresented: Binding(get: { deletingContext != nil }, set: { if !$0 { deletingContext = nil } })
        ) {
            Button(model.t(.delete), role: .destructive) {
                if let deletingContext { Task { await model.deleteContext(deletingContext) } }
            }
        } message: {
            Text(model.t(.deleteContextMessage))
        }
        .confirmationDialog(
            model.t(.removeWorkspaceTitle),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })
        ) {
            Button(model.t(.remove), role: .destructive) {
                if let removing { Task { await model.removeWorkspace(removing.id) } }
            }
        } message: {
            Text(model.t(.removeWorkspaceMessage))
        }
    }

    @ViewBuilder
    private func structureRow(_ branch: StructureBranch) -> some View {
        switch branch.kind {
        case .collection(let id):
            HStack(spacing: 8) {
                ItemIconView(symbol: branch.symbol, image: branch.iconImage, size: 18)
                Text(branch.title).lineLimit(1)
            }
            .siriEntity(CollectionEntity.self, id: id)
        case .context(let id):
            HStack(spacing: 8) {
                ItemIconView(symbol: branch.symbol, image: branch.iconImage, color: branch.color ?? ContextKind.defaultColor, size: 18)
                Text(branch.title).font(Theme.idea(13.5)).lineLimit(1)
            }
            .siriEntity(ContextEntity.self, id: id)
        case .asset(let id):
            EmptyView()
                .siriEntity(AssetEntity.self, id: id)
        }
    }

    @ViewBuilder
    private func structureMenu(_ branch: StructureBranch) -> some View {
        switch branch.kind {
        case .collection(let id):
            Button(model.t(.viewDetails)) { model.sidebarSelection = branch.selection }
            Button(model.t(.newChildSet)) {
                editingSet = CollectionItem(id: "", name: "", description: "", parentID: id)
            }
            Button(model.t(.newContext)) { setForNewContext = id }
            Button(model.t(.addToSet)) {
                Task { await model.addToCollection(id, assets: Array(model.browserSelection)) }
            }
            .disabled(model.browserSelection.isEmpty)
            Button(model.t(.relateSets)) { relatingSet = id }
            Button(model.t(.chooseIcon)) { iconOwner = IconOwner(kind: .collection, ownerID: id) }
            if let collection = collectionState.item(id) {
                Button(model.t(.rename)) { editingSet = collection }
            }
            Divider()
            Button(model.t(.deleteSet), role: .destructive) {
                if let collection = collectionState.item(id) { deletingSet = collection }
            }
        case .context(let id):
            Button(model.t(.viewDetails)) { model.sidebarSelection = branch.selection }
            Button(model.t(.newChildContext)) { childContextParent = id }
            Button(model.t(.addToSet)) { addingContexts = [id] }
            Button(model.t(.chooseIcon)) { iconOwner = IconOwner(kind: .context, ownerID: id) }
            if let context = contextState.contexts.first(where: { $0.id == id }) {
                Divider()
                Button(model.t(.deleteContext), role: .destructive) { deletingContext = context }
            }
        case .asset(let id):
            Button(model.t(.viewDetails)) { model.sidebarSelection = branch.selection }
            Button(model.t(.relateFiles)) {
                let fileID = id
                DispatchQueue.main.async { relatingFile = RowTarget(id: fileID) }
            }
            if let node = model.index.byID[id], !node.isMissing {
                Button(model.t(.open)) { NSWorkspace.shared.open(node.url) }
                Button(model.t(.showInFinder)) { NSWorkspace.shared.activateFileViewerSelecting([node.url]) }
            }
        }
    }
}

private struct SectionHeader: View {
    let title: String
    let addHelp: String
    let onAdd: () -> Void

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Button(action: onAdd) {
                Image(systemName: "plus")
            }
            .buttonStyle(.plain)
            .help(addHelp)
            .accessibilityLabel(addHelp)
        }
    }
}

private struct WorkspaceRow: View {
    let workspace: Workspace
    var isActive = false
    let status: ScanStatus?
    let isSyncing: Bool
    let error: String?
    let language: AppLanguage

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "square.stack.3d.down.right")
                .foregroundStyle(isActive ? Theme.text : Theme.textSecondary)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(workspace.name)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if status != nil || isSyncing {
                MaterialActivityDot()
            } else if error != nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 3)
        .help(error.map { L10n.message($0, language) } ?? workspace.path)
    }

    private var subtitle: String {
        if let status {
            if let remaining = status.remaining {
                return "\(L10n.text(.indexing, language)) · \(String(format: L10n.text(.remaining, language), L10n.duration(remaining, language)))"
            }
            return String(format: L10n.text(.indexingItems, language), status.itemCount.formatted())
        }
        if let count = workspace.itemCount { return String(format: L10n.text(.itemsCount, language), count.formatted()) }
        return workspace.path
    }
}

private struct ContextRow: View {
    let context: ContextItem
    let itemCount: Int
    let language: AppLanguage

    var body: some View {
        HStack(spacing: 9) {
            KindBadge(symbol: context.symbol, color: context.color, size: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(context.title)
                    .font(Theme.idea(13.5))
                    .lineLimit(1)
                Text("\(language.pick(en: context.kindName, tr: context.kindNameTR)) · \(language.pick(en: context.status.name, tr: context.status.nameTR))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if itemCount > 0 {
                Text("\(itemCount)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .opacity(context.status.isClosed ? 0.6 : 1)
    }
}

private struct WelcomeView: View {
    @ObservedObject var model: AppModel
    let onAddWorkspace: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            IdentitySculpture()
            Text(model.t(.identityTagline).uppercased())
                .font(.system(size: 9, weight: .semibold)).tracking(2)
                .foregroundStyle(Theme.textSecondary)
            Text(model.t(.welcomeTitle))
                .font(Theme.idea(34, weight: .medium))
            Text(model.t(.welcomeBody))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 420)
            Button(action: onAddWorkspace) {
                Label(model.t(.addWorkspace), systemImage: "plus")
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .overlay { IdentityBorder(shape: RoundedRectangle(cornerRadius: 7), width: 1) }
            .padding(.top, 8)
        }
        .padding(40)
    }
}

// MARK: - Workspace

private struct LinkRequest: Identifiable {
    let id = UUID()
    let assetIDs: [String]
}

private struct WorkspaceView: View {
    @ObservedObject var model: AppModel
    let workspace: Workspace

    /// Folder shown by the table; nil is the root. Kept on the model so Back can restore it.
    @State private var selection = Set<String>()
    @State private var sortOrder: [KeyPathComparator<FileRow>] = []
    @SceneStorage("fileColumns") private var columns = TableColumnCustomization<FileRow>()
    @State private var linkRequest: LinkRequest?
    @State private var addingToSet: [String]?
    @State private var relatingFile: RowTarget?
    @State private var showingInspector = false
    @State private var previewURL: URL?

    private var currentFolderID: String? {
        guard let folderID = model.browseFolderID, model.index.byID[folderID] != nil else { return nil }
        return folderID
    }

    private var selectedNodes: [FileNode] {
        selection.compactMap { model.index.byID[$0] }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if let error = model.workspaceErrors[workspace.id] {
                Label(model.say(error), systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .textSelection(.enabled)
            }

            switch model.currentView {
            case .form, .table:
                // Table stays out of the switcher. Tree covers it until it is brought back.
                breadcrumb
                FormView(model: model, folderID: currentFolderID, selection: $selection, sortOrder: sortOrder,
                         menu: itemMenu, onPrimary: primaryAction)
                    .onKeyPress(.space) { quickLook() }
                    .overlay {
                        if model.index.count > 0, model.children(of: currentFolderID).isEmpty {
                            MaterialEmptyState(title: model.t(.emptyFolder)).allowsHitTesting(false)
                        }
                    }
            case .tree:
                FileTable(model: model, mode: .tree, selection: $selection, sortOrder: $sortOrder,
                          columns: $columns, menu: itemMenu, onPrimary: primaryAction)
                    .onKeyPress(.space) { quickLook() }
                    .card()
            case .graph:
                GraphView(
                    model: model,
                    place: model.children(of: currentFolderID).map { .file($0) },
                    detailFollowsSelection: false,
                    detailOpen: showingInspector,
                    onInspect: { showingInspector = true },
                    onCloseDetail: { showingInspector = false },
                    onOpenAsset: { open([$0]) }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .card()
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 16)
        .onChange(of: model.currentView) { selection = [] }
        .onChange(of: selection) { model.browserSelection = selection }
        .onChange(of: model.pendingSelection) { _, ids in
            guard !ids.isEmpty else { return }
            selection = ids
            showingInspector = true
            model.pendingSelection = []
        }
        .onAppear {
            if !model.pendingSelection.isEmpty {
                selection = model.pendingSelection
                showingInspector = true
                model.pendingSelection = []
            }
        }
        .sheet(item: $linkRequest) { request in
            LinkAssetsSheet(model: model, assetIDs: request.assetIDs)
        }
        .sheet(isPresented: Binding(get: { addingToSet != nil }, set: { if !$0 { addingToSet = nil } })) {
            AddToCollectionSheet(model: model, assetIDs: addingToSet ?? [])
        }
        .sheet(item: $relatingFile) { target in
            RelateFileSheet(model: model, sourceID: target.id)
        }
        .quickLookPreview($previewURL, in: selectedNodes.filter { $0.kind != .folder && !$0.isMissing }.map(\.url))
        .inspector(isPresented: Binding(
            get: { showingInspector && model.currentView != .graph },
            set: { showingInspector = $0 }
        )) {
            Group {
                if selection.count == 1, let node = selectedNodes.first {
                    AssetInspector(model: model, asset: node)
                        .id(node.id)
                } else {
                    ContentUnavailableView(
                        model.t(.noSelection),
                        systemImage: "info.circle",
                        description: Text(model.t(.noSelectionDetail))
                    )
                }
            }
            .inspectorColumnWidth(min: 260, ideal: 320)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            IdentityHeading(eyebrow: model.t(.workspaces), title: workspace.name, subtitle: workspace.path)

            Spacer()

            ScanStatusView(model: model, activity: model.activity, workspace: workspace) {
                model.cancelScan(workspace.id)
            }

            if model.currentView != .graph {
                Button {
                    linkRequest = LinkRequest(assetIDs: Array(selection))
                } label: {
                    Label(model.t(.linkToContexts), systemImage: "link")
                }
                .disabled(selection.isEmpty)
                .help(model.t(.linkHelp))
            }

            Button {
                showingInspector.toggle()
            } label: {
                Label(model.t(.info), systemImage: "info.circle")
            }
            .help(model.t(.infoHelp))

            Button {
                Task { await model.rescan(workspace.id) }
            } label: {
                Label(model.t(.rescan), systemImage: "arrow.clockwise")
            }
            .help(model.t(.rescanHelp))
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .controlSize(.large)
        .identityHeader()
    }

    private var breadcrumb: some View {
        let chain = model.ancestry(of: currentFolderID)
        return HStack(spacing: 2) {
            Button {
                enter(chain.dropLast().last?.id)
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.borderless)
            .disabled(chain.count < 2)
            .help(model.t(.enclosingFolder))
            .accessibilityLabel(model.t(.enclosingFolder))

            ForEach(Array(chain.enumerated()), id: \.element.id) { index, folder in
                if index > 0 {
                    Image(systemName: "chevron.compact.right")
                        .foregroundStyle(.tertiary)
                }
                let isLast = index == chain.count - 1
                Button {
                    enter(index == 0 ? nil : folder.id)
                } label: {
                    HStack(spacing: 4) {
                        FileIcon(node: folder, size: 14)
                        Text(index == 0 ? workspace.name : folder.name)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(isLast ? Theme.accentSoft : .clear, in: Capsule())
                    .overlay { if isLast { IdentityBorder(shape: Capsule(), width: 0.75) } }
                }
                .buttonStyle(.plain)
                .foregroundStyle(isLast ? Theme.accent : .secondary)
                .disabled(isLast)
            }
        }
        .lineLimit(1)
        .font(.callout)
    }

    // MARK: Actions

    @ViewBuilder
    private func itemMenu(_ ids: Set<String>) -> some View {
        let nodes = ids.compactMap { model.index.byID[$0] }
        if !nodes.isEmpty {
            Button(model.t(.viewDetails)) {
                selection = ids
                showingInspector = true
            }
            Button(model.t(.open)) { open(nodes) }
                .disabled(nodes.allSatisfy(\.isMissing))
            if nodes.count == 1, let folder = nodes.first, folder.kind == .folder, browsesFolders {
                Button(model.t(.showContents)) { enter(folder.id) }
            }
            Button(model.t(.quickLook)) {
                selection = ids
                previewURL = nodes.first { $0.kind != .folder && !$0.isMissing }?.url
            }
            .disabled(!nodes.contains { $0.kind != .folder && !$0.isMissing })
            Divider()
            Button(model.t(.linkToContexts)) {
                linkRequest = LinkRequest(assetIDs: Array(ids))
            }
            Button(model.t(.addToSet)) { addingToSet = Array(ids) }
            if nodes.count == 1, let node = nodes.first {
                Button(model.t(.relateFiles)) {
                    let fileID = node.id
                    DispatchQueue.main.async { relatingFile = RowTarget(id: fileID) }
                }
                    .disabled(node.isMissing)
            }
            Button(model.t(.showInFinder)) {
                NSWorkspace.shared.activateFileViewerSelecting(nodes.filter { !$0.isMissing }.map(\.url))
            }
        }
    }

    /// Table and Form open one folder at a time. Tree stays put and expands the row itself.
    private var browsesFolders: Bool {
        model.currentView == .table || model.currentView == .form
    }

    /// Double-click or Return: folders are entered in the table and form, and toggled in the tree; everything else opens.
    private func primaryAction(_ ids: Set<String>) {
        let nodes = ids.compactMap { model.index.byID[$0] }
        if browsesFolders, nodes.count == 1, let folder = nodes.first, folder.kind == .folder {
            enter(folder.id)
        } else if model.currentView == .tree, nodes.allSatisfy({ $0.kind == .folder }) {
            return
        } else {
            open(nodes)
        }
    }

    private func enter(_ id: String?) {
        selection = []
        model.openFolder(id)
    }

    private func open(_ nodes: [FileNode]) {
        for node in nodes where !node.isMissing {
            if !NSWorkspace.shared.open(node.url) {
                model.actionError = "openFailed|\(node.name)"
            }
        }
    }

    private func quickLook() -> KeyPress.Result {
        guard previewURL == nil,
              let url = selectedNodes.first(where: { $0.kind != .folder && !$0.isMissing })?.url else { return .ignored }
        previewURL = url
        return .handled
    }
}

/// Progress and estimate for the running scan, or the item count when idle.
private struct ScanStatusView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var activity: Activity
    let workspace: Workspace
    let onCancel: () -> Void

    var body: some View {
        if let status = activity.scanStatus[workspace.id] {
            HStack(spacing: 8) {
                MaterialActivityDot()
                VStack(alignment: .trailing, spacing: 3) {
                    if let fraction = status.fraction {
                        ProgressView(value: fraction)
                            .frame(width: 140)
                    } else {
                        ProgressView()
                            .progressViewStyle(.linear)
                            .frame(width: 140)
                    }
                    Text(detail(status))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Button(action: onCancel) {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help(model.t(.stopHelp))
                .accessibilityLabel(model.t(.stopScanning))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.raised, in: Capsule())
        } else if activity.syncing.contains(workspace.id) {
            HStack(spacing: 6) {
                MaterialActivityDot()
                Text(model.t(.syncing)).font(.caption).foregroundStyle(.secondary)
            }
        } else if let count = workspace.itemCount {
            Text(String(format: model.t(.itemsCount), count.formatted()))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func detail(_ status: ScanStatus) -> String {
        let items = String(format: model.t(.itemsCount), status.itemCount.formatted())
        guard let remaining = status.remaining else { return "\(items) · \(model.t(.estimating))" }
        return "\(items) · \(String(format: model.t(.remaining), L10n.duration(remaining, model.language)))"
    }
}

/// Ends text editing when the click lands outside the field that has focus.
struct FocusResign: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { ResignView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class ResignView: NSView {
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                guard let self, let window = event.window, window == self.window,
                      let responder = window.firstResponder as? NSView else { return event }
                let point = responder.convert(event.locationInWindow, from: nil)
                if !responder.bounds.contains(point) {
                    window.makeFirstResponder(nil)
                }
                return event
            }
        }

        deinit {
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
    }
}

#if DEBUG
#Preview {
    ContentView(model: AppModel(scanner: DefaultFolderScanner(), store: try! AssetStore(url: nil)))
}
#endif
