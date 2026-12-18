import Combine
import Foundation

/// Application coordination: which workspace is open, where Back and Forward land, and the shared error.
/// Contexts, sets, and feature templates keep their own state. See `docs/ARCHITECTURE.md`.
final class AppModel: ObservableObject {
    @Published var sidebarSelection: SidebarSelection? {
        didSet { selectionChanged(from: oldValue) }
    }
    /// The index load started by the latest workspace selection. Callers that change the selection can await it.
    private var selectionLoad: Task<Void, Never>?
    @Published var currentView: AppView = .form
    @Published private(set) var language: AppLanguage = .system
    @Published private(set) var storeError: String?

    private let engine: WorkspaceEngine
    private var cancellables: Set<AnyCancellable> = []

    var workspaces: [Workspace] { engine.workspaces }
    var activeWorkspaceID: String? { engine.activeWorkspaceID }
    var index: FileIndex { engine.index }
    var activity: Activity { engine.activity }
    var workspaceErrors: [String: String] { engine.errors }

    /// Files the browser has selected. The sidebar uses this when adding content to a set.
    @Published var browserSelection: Set<String> = []
    /// Folder open in the workspace browser. Nil is the workspace root.
    @Published var browseFolderID: String?
    /// Set when a relation asks the browser to select an item after opening its folder.
    @Published var pendingSelection: Set<String> = []
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    private var trail: [BrowseLocation] = []
    private var trailIndex = -1
    private var applyingHistory = false
    @Published var actionError: String?

    private let store: AssetStore
    let features: FeatureCatalog
    let contextState: ContextsModel
    let collectionState: CollectionsModel
    let mutationFeedback = MutationFeedback()
    private var started = false
    /// The load started by the first `start()` call. Later callers wait for this same load.
    private var startTask: Task<Void, Never>?
    /// Set once the user, or a saved choice, picks a language. System changes no longer replace it.
    private var languagePinned = false

    init(scanner: FolderScanning = DefaultFolderScanner(), store: AssetStore) {
        self.store = store
        features = FeatureCatalog(store: store)
        contextState = ContextsModel(store: store)
        collectionState = CollectionsModel(store: store)
        engine = WorkspaceEngine(scanner: scanner, store: store)
        let report: (String) -> Void = { [weak self] message in self?.actionError = message }
        features.report = report
        contextState.report = report
        collectionState.report = report
        let feedback = mutationFeedback
        contextState.onCommit = { feedback.confirm($0) }
        collectionState.onCommit = { feedback.confirm($0) }
        contextState.refreshCollections = { [weak self] in await self?.collectionState.reload() }
        engine.onVisibleIndexChanged = { [weak self] in
            await self?.contextState.reloadFileFacts()
            await self?.collectionState.reloadMembers()
        }
        engine.onWarning = report
        engine.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, !self.languagePinned else { return }
                let next = AppLanguage.system
                if next != self.language { self.language = next }
            }
            .store(in: &cancellables)
    }

    /// The model the window and Siri share. Created once, before either of them starts.
    static let launchModel = AppModel()

    /// Uses the on-disk store, falling back to an in-memory one so the app still runs.
    /// `--uitest` opens memory only, so UI tests never touch the library on disk.
    convenience init() {
        let store: AssetStore
        var storeError: String?
        if CommandLine.arguments.contains("--uitest") {
            store = try! AssetStore(url: nil)
        } else {
            do {
                store = try AssetStore.openDefault()
            } catch {
                store = try! AssetStore(url: nil)
                storeError = "Store unavailable, nothing will be saved: \(error)"
            }
        }
        self.init(store: store)
        self.storeError = storeError
    }

    var activeWorkspace: Workspace? { engine.activeWorkspace }

    private func selectionChanged(from old: SidebarSelection?) {
        guard old != sidebarSelection else { return }
        if case let .workspace(id) = sidebarSelection, id != engine.activeWorkspaceID {
            selectionLoad = Task { await engine.setActive(id) }
        }
        if !applyingHistory {
            if case .workspace = sidebarSelection { browseFolderID = nil }
            record(BrowseLocation(selection: sidebarSelection, folderID: browseFolderID))
        }
    }

    // MARK: - Lifecycle

    /// Shows what the store already knows right away, then brings every workspace up to date in the background.
    /// A second caller, such as Siri arriving while the window is still loading, waits until that load finishes.
    @MainActor
    func start() async {
        if let startTask {
            await startTask.value
            return
        }
        let task = Task { @MainActor in
            await self.loadLibrary()
        }
        startTask = task
        await task.value
    }

    @MainActor
    private func loadLibrary() async {
        guard !started else { return }
        started = true
        await loadLanguage()
        await features.reload()
        await contextState.reload()
        await collectionState.reload()
        await perform { try await engine.loadStored() }
        if sidebarSelection == nil, let first = workspaces.first {
            sidebarSelection = .workspace(first.id)
            await selectionLoad?.value
        }
        engine.activateAll()
    }

    /// Adds a folder as a workspace and indexes it. Returns once the first scan is done.
    @MainActor
    func addWorkspace(_ url: URL) async {
        guard let workspace = await engine.add(url) else { return }
        sidebarSelection = .workspace(workspace.id)
        await selectionLoad?.value
    }

    @MainActor
    func renameWorkspace(_ id: String, to name: String) async {
        await engine.rename(id, to: name)
    }

    /// Stops watching and forgets the workspace. Files on disk are never touched.
    @MainActor
    func removeWorkspace(_ id: String) async {
        let wasActive = activeWorkspaceID == id
        await engine.remove(id)
        if wasActive {
            sidebarSelection = workspaces.first.map { .workspace($0.id) }
        }
        await contextState.reloadFileFacts()
        await collectionState.reload()
    }

    /// Full rescan, for when the user wants certainty rather than trusting the change journal.
    @MainActor
    func rescan(_ id: String) async {
        await engine.rescan(id)
    }

    @MainActor
    func cancelScan(_ id: String) {
        engine.cancelScan(id)
    }

    @MainActor
    func setLanguage(_ language: AppLanguage) {
        languagePinned = true
        self.language = language
        let raw = language.rawValue
        Task { try? await store.setData(Data(raw.utf8), forKey: "language") }
    }

    @MainActor
    private func loadLanguage() async {
        guard let data = try? await store.data(forKey: "language"),
              let raw = String(data: data, encoding: .utf8),
              let saved = AppLanguage(rawValue: raw) else { return }
        languagePinned = true
        language = saved
    }

    // MARK: - Folders

    var rootNode: FileNode? { index.root }

    /// Direct children of `folderID`, folders first. `nil` means the workspace root.
    func children(of folderID: String?) -> [FileNode] {
        guard let parent = folderID ?? index.rootID else { return [] }
        return index.children(of: parent)
    }

    /// From the root down to `folderID`, both included.
    func ancestry(of folderID: String?) -> [FileNode] {
        index.ancestry(of: folderID)
    }

    /// Opens a folder in the current workspace and remembers it for Back.
    func openFolder(_ id: String?) {
        browseFolderID = id
        record(BrowseLocation(selection: sidebarSelection, folderID: id))
    }

    func goBack() {
        guard trailIndex > 0 else { return }
        moveHistory(to: trailIndex - 1)
    }

    func goForward() {
        guard trailIndex + 1 < trail.count else { return }
        moveHistory(to: trailIndex + 1)
    }

    /// One stored file or folder, for a caller that already has its id.
    func storedAsset(_ id: String) async -> FileNode? {
        do { return try await store.asset(id: id) }
        catch {
            actionError = String(describing: error)
            return nil
        }
    }

    /// Opens the workspace and folder that contain this item, and selects it there.
    @MainActor
    func revealAsset(_ id: String) async {
        var node: FileNode?
        do { node = try await store.asset(id: id) } catch {
            actionError = String(describing: error)
            return
        }
        guard let node else { return }
        guard let workspace = workspace(containing: node.path) else {
            actionError = "fileNotInWorkspace|\(node.name)"
            return
        }
        applyingHistory = true
        sidebarSelection = .workspace(workspace.id)
        await selectionLoad?.value
        let rootID = index.rootID
        browseFolderID = (node.parentID == nil || node.parentID == rootID) ? nil : node.parentID
        applyingHistory = false
        pendingSelection = [node.id]
        record(BrowseLocation(selection: sidebarSelection, folderID: browseFolderID))
    }

    private func workspace(containing path: String) -> Workspace? {
        workspaces
            .filter { path == $0.path || path.hasPrefix($0.path.hasSuffix("/") ? $0.path : $0.path + "/") }
            .max { $0.path.count < $1.path.count }
    }

    private func moveHistory(to index: Int) {
        applyingHistory = true
        trailIndex = index
        let place = trail[index]
        browseFolderID = place.folderID
        sidebarSelection = place.selection
        applyingHistory = false
        updateTrailButtons()
    }

    private func record(_ place: BrowseLocation) {
        guard place.selection != nil else { return }
        if trailIndex >= 0, trail.indices.contains(trailIndex), trail[trailIndex] == place {
            updateTrailButtons()
            return
        }
        if trailIndex < trail.count - 1 {
            trail.removeSubrange((trailIndex + 1)...)
        }
        trail.append(place)
        trailIndex = trail.count - 1
        updateTrailButtons()
    }

    private func updateTrailButtons() {
        canGoBack = trailIndex > 0
        canGoForward = trailIndex >= 0 && trailIndex < trail.count - 1
    }

    // MARK: - Contexts

    var selectedContext: ContextItem? {
        guard case let .context(id) = sidebarSelection else { return nil }
        return contextState.contexts.first { $0.id == id }
    }

    /// Opens the new context in the sidebar. The record itself is written by `ContextsModel`.
    @MainActor
    @discardableResult
    func createContext(kindID: String, title: String, parentID: String? = nil, select: Bool = true) async -> ContextItem? {
        let pending = mutationFeedback.begin()
        let created = await contextState.createContext(kindID: kindID, title: title, parentID: parentID)
        mutationFeedback.dismiss(pending)
        if select, let created { sidebarSelection = .context(created.id) }
        return created
    }

    @MainActor
    func updateContext(_ item: ContextItem) async {
        await contextState.updateContext(item)
    }

    @MainActor
    func deleteContext(_ item: ContextItem) async {
        let wasSelected = selectedContext?.id == item.id
        await contextState.deleteContext(item.id)
        if wasSelected { sidebarSelection = activeWorkspaceID.map { .workspace($0) } }
    }

    @MainActor
    func link(assetIDs: [String], to contextIDs: [String], role roleID: String) async {
        await contextState.link(assetIDs: assetIDs, to: contextIDs, role: roleID)
    }

    @MainActor
    func unlink(_ link: AssetLink) async {
        await contextState.unlink(link)
    }

    @MainActor
    func relateSelected(typeID: String, to targetID: String) async {
        guard let source = selectedContext, source.id != targetID else { return }
        await contextState.relate(source.id, typeID: typeID, to: targetID)
    }

    @MainActor
    func unrelate(_ relation: ContextRelation) async {
        await contextState.unrelate(relation)
    }

    /// How many descendants a single "include what is inside" may add.
    static let descendantCap = 2000

    /// Ids under `rootID`, not including it. Empty, with an error, when the folder is past the cap.
    func descendantIDs(of rootID: String) -> [String] {
        var result: [String] = []
        var queue = [rootID]
        var seen: Set<String> = [rootID]
        while let id = queue.popLast() {
            for child in index.children(of: id) {
                if seen.insert(child.id).inserted {
                    result.append(child.id)
                    if child.kind == .folder { queue.append(child.id) }
                    if result.count > Self.descendantCap {
                        actionError = "tooManyDescendants|\(Self.descendantCap)"
                        return []
                    }
                }
            }
        }
        return result
    }

    /// `descendants` adds the indexed contents of any folders in `ids`.
    func expanding(_ ids: [String], descendants: Bool) -> [String] {
        guard descendants else { return ids }
        var all = ids
        var seen = Set(ids)
        for id in ids {
            for child in descendantIDs(of: id) where seen.insert(child).inserted {
                all.append(child)
            }
        }
        return all
    }

    func file(at url: URL) -> FileNode? {
        let paths = [url.path, url.standardizedFileURL.path, url.standardizedFileURL.resolvingSymlinksInPath().path]
        return index.byID.values.first { paths.contains($0.path) }
    }

    func files(matching query: String, limit: Int = 30) -> [FileNode] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        var hits: [FileNode] = []
        for node in index.byID.values where node.name.localizedStandardContains(needle) {
            hits.append(node)
            if hits.count == 80 { break }
        }
        return hits
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .prefix(limit)
            .map { $0 }
    }

    @MainActor
    @discardableResult
    func createCollection(name: String, description: String, parentID: String? = nil, select: Bool = true) async -> CollectionItem? {
        let pending = mutationFeedback.begin()
        let created = await collectionState.create(name: name, description: description, parentID: parentID)
        mutationFeedback.dismiss(pending)
        if select, let created { sidebarSelection = .collection(created.id) }
        return created
    }

    @MainActor
    func updateCollection(_ item: CollectionItem) async {
        await collectionState.update(item)
    }

    @MainActor
    func deleteCollection(_ id: String) async {
        let wasSelected: Bool
        if case .collection(let selected) = sidebarSelection { wasSelected = selected == id } else { wasSelected = false }
        await collectionState.delete(id)
        if wasSelected { sidebarSelection = activeWorkspaceID.map { .workspace($0) } }
    }

    @MainActor
    func addToCollection(_ collectionID: String, contexts: [String] = [], assets: [String] = [], descendants: Bool = false) async {
        await collectionState.add(collectionID: collectionID, contexts: contexts, assets: expanding(assets, descendants: descendants))
    }

    @MainActor
    func removeFromCollection(_ collectionID: String, kind: CollectionMemberKind, memberID: String) async {
        await collectionState.remove(collectionID: collectionID, kind: kind, memberID: memberID)
    }

    @MainActor
    func relateCollections(_ sourceID: String, typeID: String, to targetID: String) async {
        await collectionState.relate(sourceID, typeID: typeID, to: targetID)
    }

    @MainActor
    func setContextIcon(_ id: String, symbol: String, image: Data?) async {
        await contextState.setIcon(id, symbol: symbol, image: image)
    }

    @MainActor
    func setCollectionIcon(_ id: String, symbol: String, image: Data?) async {
        await collectionState.setIcon(id, symbol: symbol, image: image)
    }

    func relateAssets(_ sourceID: String, typeID: String, to targetID: String, note: String = "") async {
        await contextState.relateAssets(sourceID, typeID: typeID, to: targetID, note: note)
    }

    /// Indexed files and folders. A set or a context limits the list to its members; otherwise every workspace is searched.
    func searchObjects(name: String, collectionID: String?, contextID: String?, excluding: String?) async -> [FileNode] {
        let roots = workspaces.map(\.path)
        do {
            return try await store.searchAssets(
                name: name, roots: roots, collectionID: collectionID, contextID: contextID, excluding: excluding
            )
        } catch {
            return []
        }
    }

    @MainActor
    func assetRelations(of assetID: String) async -> [AssetRelation] {
        var rows: [AssetRelation] = []
        await perform { rows = try await store.assetRelations(of: assetID) }
        return rows
    }

    /// `value == nil` removes the key.
    @MainActor
    func setMetadata(_ owner: MetadataOwner, _ ownerID: String, key: String, value: String?) async {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        await perform {
            try await store.setMetadata(owner, ownerID, key: key, value: value)
            mutationFeedback.confirm(.saved)
        }
    }

    /// Detail for a context that is not necessarily the one selected in the sidebar.
    @MainActor
    func contextRecord(_ id: String) async -> ContextDetail? {
        var detail: ContextDetail?
        await perform {
            detail = ContextDetail(
                links: try await store.links(inContext: id),
                relations: try await store.relations(of: id),
                metadata: try await store.metadata(.context, id)
            )
        }
        return detail
    }

    @MainActor
    func assetDetail(_ assetID: String) async -> AssetDetail? {
        var detail: AssetDetail?
        await perform {
            detail = AssetDetail(
                links: try await store.links(ofAsset: assetID),
                metadata: try await store.metadata(.asset, assetID)
            )
        }
        return detail
    }

    @MainActor
    @discardableResult
    func createKind(en: String, tr: String, symbol: String) async -> String? {
        await contextState.createKind(en: en, tr: tr, symbol: symbol)
    }

    @MainActor
    func updateKind(_ kind: ContextKind) async { await contextState.updateKind(kind) }

    @MainActor
    func deleteKind(_ kind: ContextKind) async { await contextState.deleteKind(kind) }

    @MainActor
    func addStatus(to kind: ContextKind, en: String, tr: String, isClosed: Bool) async {
        await contextState.addStatus(to: kind, en: en, tr: tr, isClosed: isClosed)
    }

    @MainActor
    func updateStatus(_ status: ContextStatus) async { await contextState.updateStatus(status) }

    @MainActor
    func deleteStatus(_ status: ContextStatus) async { await contextState.deleteStatus(status) }

    @MainActor
    func moveStatus(_ status: ContextStatus, by offset: Int) async {
        await contextState.moveStatus(status, by: offset)
    }

    @MainActor
    @discardableResult
    func createRole(en: String, tr: String, archiveBehavior: ArchiveBehavior) async -> Role? {
        await contextState.createRole(en: en, tr: tr, archiveBehavior: archiveBehavior)
    }

    @MainActor
    func updateRole(_ role: Role) async { await contextState.updateRole(role) }

    @MainActor
    func deleteRole(_ role: Role) async { await contextState.deleteRole(role) }

    @MainActor
    func createRelationType(label: String, labelTR: String, inverse: String, inverseTR: String) async {
        await contextState.createRelationType(label: label, labelTR: labelTR, inverse: inverse, inverseTR: inverseTR)
    }

    @MainActor
    func updateRelationType(_ type: RelationType) async { await contextState.updateRelationType(type) }

    @MainActor
    func deleteRelationType(_ type: RelationType) async { await contextState.deleteRelationType(type) }

    func collection(_ id: String) -> CollectionItem? {
        collectionState.item(id)
    }

    /// Sidebar tree. A context with a parent sits under that parent. A root context sits under each set it belongs to, or at the root when it belongs to none.
    func structureBranches(contexts: [ContextItem], collections: [CollectionItem], members: [CollectionMember]) -> [StructureBranch] {
        let setsByParent = Dictionary(grouping: collections, by: { $0.parentID ?? "" })
        let contextsByParent = Dictionary(grouping: contexts, by: { $0.parentID ?? "" })
        let membersBySet = Dictionary(grouping: members, by: \.collectionID)
        var contextByID: [String: ContextItem] = [:]
        for item in contexts { contextByID[item.id] = item }
        let contextsInASet = Set(members.filter { $0.kind == .context }.map(\.memberID))

        func contextNode(_ item: ContextItem, seen: inout Set<String>) -> StructureBranch? {
            guard seen.insert(item.id).inserted else { return nil }
            let kids = (contextsByParent[item.id] ?? []).compactMap { contextNode($0, seen: &seen) }
            return StructureBranch(
                kind: .context(item.id), title: item.title,
                symbol: item.iconSymbol.isEmpty ? item.symbol : item.iconSymbol,
                color: item.color, iconImage: item.iconImage,
                children: kids.isEmpty ? nil : kids
            )
        }

        func setNode(_ set: CollectionItem, seenSets: inout Set<String>, seenContexts: inout Set<String>) -> StructureBranch? {
            guard seenSets.insert(set.id).inserted else { return nil }
            var kids: [StructureBranch] = []
            for child in setsByParent[set.id] ?? [] {
                if let node = setNode(child, seenSets: &seenSets, seenContexts: &seenContexts) { kids.append(node) }
            }
            for member in membersBySet[set.id] ?? [] where member.kind == .context {
                guard let item = contextByID[member.memberID], item.parentID == nil else { continue }
                if let node = contextNode(item, seen: &seenContexts) { kids.append(node) }
            }
            return StructureBranch(
                kind: .collection(set.id), title: set.name, symbol: set.iconSymbol.isEmpty ? IconChoices.setSymbol : set.iconSymbol,
                color: nil, iconImage: set.iconImage,
                children: kids.isEmpty ? nil : kids
            )
        }

        var seenSets = Set<String>()
        var seenContexts = Set<String>()
        var roots: [StructureBranch] = []
        for set in setsByParent[""] ?? [] {
            if let node = setNode(set, seenSets: &seenSets, seenContexts: &seenContexts) { roots.append(node) }
        }
        for item in contextsByParent[""] ?? [] where !contextsInASet.contains(item.id) {
            if let node = contextNode(item, seen: &seenContexts) { roots.append(node) }
        }
        return roots
    }

    func entries(in selection: SidebarSelection) -> [BrowseEntry] {
        entries(
            in: selection,
            contexts: contextState.contexts,
            links: contextState.allLinks,
            collections: collectionState.collections,
            members: collectionState.members
        )
    }

    func entries(
        in selection: SidebarSelection,
        contexts: [ContextItem],
        links: [AssetLink],
        collections: [CollectionItem],
        members: [CollectionMember]
    ) -> [BrowseEntry] {
        switch selection {
        case .collection(let id):
            return collectionEntries(id, contexts: contexts, collections: collections, members: members)
        case .context(let id):
            return contextEntries(id, contexts: contexts, links: links)
        case .workspace, .asset:
            return []
        }
    }

    /// Contexts drawn when the graph is opened on a set or a context. Nil means every context.
    func graphContextIDs(for selection: SidebarSelection) -> Set<String>? {
        switch selection {
        case .workspace, .asset:
            return nil
        case .context(let id):
            var ids = Set<String>()
            func walk(_ id: String) {
                guard ids.insert(id).inserted else { return }
                for child in contextState.contexts where child.parentID == id { walk(child.id) }
            }
            walk(id)
            return ids
        case .collection(let id):
            var ids = Set(collectionState.members.filter { $0.collectionID == id && $0.kind == .context }.map(\.memberID))
            var pending = Array(ids)
            while let current = pending.popLast() {
                for child in contextState.contexts where child.parentID == current && ids.insert(child.id).inserted {
                    pending.append(child.id)
                }
            }
            return ids
        }
    }

    private func collectionEntries(
        _ id: String, contexts: [ContextItem], collections: [CollectionItem], members allMembers: [CollectionMember]
    ) -> [BrowseEntry] {
        var entries: [BrowseEntry] = collections.filter { $0.parentID == id }.map { .collection($0) }
        let members = allMembers.filter { $0.collectionID == id }
        let memberContexts = Set(members.filter { $0.kind == .context }.map(\.memberID))
        for item in contexts where memberContexts.contains(item.id) {
            if let parent = item.parentID, memberContexts.contains(parent) { continue }
            entries.append(.context(item))
        }
        for member in members where member.kind == .asset {
            entries.append(.file(fileNode(member)))
        }
        return entries
    }

    private func contextEntries(_ id: String, contexts: [ContextItem], links: [AssetLink]) -> [BrowseEntry] {
        var entries: [BrowseEntry] = contexts.filter { $0.parentID == id }.map { .context($0) }
        var seen = Set<String>()
        for link in links where link.context.id == id && seen.insert(link.asset.id).inserted {
            entries.append(.file(link.asset))
        }
        return entries
    }

    private func fileNode(_ member: CollectionMember) -> FileNode {
        if let node = index.byID[member.memberID] { return node }
        return FileNode(
            id: member.memberID,
            url: URL(fileURLWithPath: member.path.isEmpty ? "/" : member.path),
            kind: .file,
            name: member.name,
            path: member.path,
            modifiedAt: nil,
            sizeBytes: nil,
            isMissing: true
        )
    }

    @MainActor
    func featureTemplateUses(_ templateID: String) async -> [FeatureUse] {
        await named(await features.templatePlacements(templateID))
    }

    func featureFieldUses(_ fieldID: String) async -> [FeatureUse] {
        await named(await features.fieldPlacements(fieldID))
    }

    private func named(_ rows: [FeaturePlacement]) async -> [FeatureUse] {
        let assetIDs = rows.filter { $0.owner == FeatureOwner.asset.rawValue }.map(\.ownerID)
        let stored = (try? await store.assetNames(assetIDs)) ?? [:]
        return rows.map { row in
            FeatureUse(owner: row.owner, ownerID: row.ownerID, name: name(for: row, assets: stored), value: row.value)
        }
    }

    private func name(for row: FeaturePlacement, assets: [String: String]) -> String {
        switch row.owner {
        case FeatureOwner.asset.rawValue:
            return index.byID[row.ownerID]?.name ?? assets[row.ownerID] ?? row.ownerID
        case FeatureOwner.context.rawValue:
            return contextState.contexts.first { $0.id == row.ownerID }?.title ?? row.ownerID
        case FeatureOwner.kind.rawValue:
            guard let kind = contextState.kinds.first(where: { $0.id == row.ownerID }) else { return row.ownerID }
            return language.pick(en: kind.name, tr: kind.nameTR)
        case FeatureOwner.status.rawValue:
            for kind in contextState.kinds {
                if let status = kind.statuses.first(where: { $0.id == row.ownerID }) {
                    return language.pick(en: status.name, tr: status.nameTR)
                }
            }
            return row.ownerID
        case FeatureOwner.role.rawValue:
            guard let role = contextState.roles.first(where: { $0.id == row.ownerID }) else { return row.ownerID }
            return language.pick(en: role.name, tr: role.nameTR)
        case FeatureOwner.relation.rawValue:
            guard let type = contextState.relationTypes.first(where: { $0.id == row.ownerID }) else { return row.ownerID }
            return language.pick(en: type.label, tr: type.labelTR)
        default:
            return row.ownerID
        }
    }

    private func perform(_ body: () async throws -> Void) async {
        do {
            try await body()
        } catch {
            actionError = String(describing: error)
        }
    }

    private static func nonEmpty(_ string: String) -> String? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

struct BrowseLocation: Equatable {
    var selection: SidebarSelection?
    var folderID: String?
}

enum SidebarSelection: Hashable {
    case workspace(String)
    case collection(String)
    case context(String)
    case asset(String)
}

/// One row of the sidebar tree: a set, a context, or a file added to a set as content.
struct StructureBranch: Identifiable, Hashable {
    enum Kind: Hashable {
        case collection(String)
        case context(String)
        case asset(String)
    }

    var kind: Kind
    var title: String
    var symbol: String
    var color: String?
    var iconImage: Data? = nil
    var children: [StructureBranch]?

    var id: String {
        switch kind {
        case .collection(let id): return "set:\(id)"
        case .context(let id): return "ctx:\(id)"
        case .asset(let id): return "file:\(id)"
        }
    }

    var selection: SidebarSelection {
        switch kind {
        case .collection(let id): return .collection(id)
        case .context(let id): return .context(id)
        case .asset(let id): return .asset(id)
        }
    }
}

/// What a set or a context shows in Form, Tree and Graph, the way a folder shows its children.
enum BrowseEntry: Identifiable, Hashable {
    case collection(CollectionItem)
    case context(ContextItem)
    case file(FileNode)

    var id: String {
        switch self {
        case .collection(let item): return "set:\(item.id)"
        case .context(let item): return "ctx:\(item.id)"
        case .file(let node): return "file:\(node.id)"
        }
    }
}

struct ContextDetail {
    var links: [AssetLink]
    var relations: [ContextRelation]
    var metadata: [MetadataEntry]
}

struct AssetDetail {
    var links: [AssetLink]
    var metadata: [MetadataEntry]
}
