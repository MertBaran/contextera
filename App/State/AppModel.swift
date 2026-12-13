import Combine
import Foundation

/// Screen state. Views talk only to this type.
///
/// Workspace indexing lives in `WorkspaceEngine`. Contexts, roles and relations are read and written
/// through `AssetStore`. See `docs/ARCHITECTURE.md`.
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

    @Published private(set) var contexts: [ContextItem] = []
    @Published private(set) var collections: [CollectionItem] = []
    @Published private(set) var collectionMembers: [CollectionMember] = []
    @Published private(set) var collectionRelations: [CollectionEdge] = []
    /// Files the browser has selected. The sidebar uses this when adding content to a set.
    @Published var browserSelection: Set<String> = []
    @Published private(set) var kinds: [ContextKind] = []
    @Published private(set) var roles: [Role] = []
    @Published private(set) var relationTypes: [RelationType] = []
    @Published private(set) var archiveStates: [String: ArchiveState] = [:]
    @Published private(set) var allLinks: [AssetLink] = [] {
        didSet {
            linksByAsset = Dictionary(grouping: allLinks, by: \.asset.id)
            contextItemCounts = Dictionary(grouping: allLinks, by: \.context.id).mapValues { Set($0.map(\.asset.id)).count }
        }
    }
    @Published private(set) var linksByAsset: [String: [AssetLink]] = [:]
    /// Distinct items per context.
    @Published private(set) var contextItemCounts: [String: Int] = [:]
    @Published private(set) var allRelations: [ContextEdge] = []
    @Published private(set) var contextDetail: ContextDetail?
    /// Bumped whenever contexts or links are reloaded, so dependent views can refetch.
    @Published private(set) var revision = 0
    /// Bumped when feature templates or their values change.
    @Published private(set) var featureRevision = 0
    @Published var actionError: String?

    private let store: AssetStore
    let features: FeatureCatalog
    private var started = false

    init(scanner: FolderScanning = DefaultFolderScanner(), store: AssetStore) {
        self.store = store
        features = FeatureCatalog(store: store)
        engine = WorkspaceEngine(scanner: scanner, store: store)
        engine.onVisibleIndexChanged = { [weak self] in await self?.loadContexts() }
        engine.onWarning = { [weak self] message in self?.actionError = message }
        features.report = { [weak self] message in self?.actionError = message }
        features.onChanged = { [weak self] in self?.featureRevision += 1 }
        engine.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        features.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
    }

    /// Uses the on-disk store, falling back to an in-memory one so the app still runs.
    convenience init() {
        let store: AssetStore
        var storeError: String?
        do {
            store = try AssetStore.openDefault()
        } catch {
            store = try! AssetStore(url: nil)
            storeError = "Store unavailable, nothing will be saved: \(error)"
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
        Task { await loadContextDetail() }
    }

    // MARK: - Lifecycle

    /// Shows what the store already knows right away, then brings every workspace up to date in the background.
    @MainActor
    func start() async {
        guard !started else { return }
        started = true
        await loadLanguage()
        await features.reload()
        await loadContexts()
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
        await loadContexts()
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
        self.language = language
        let raw = language.rawValue
        Task { try? await store.setData(Data(raw.utf8), forKey: "language") }
    }

    @MainActor
    private func loadLanguage() async {
        guard let data = try? await store.data(forKey: "language"),
              let raw = String(data: data, encoding: .utf8),
              let saved = AppLanguage(rawValue: raw) else { return }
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

    // MARK: - Contexts

    var selectedContext: ContextItem? {
        guard case let .context(id) = sidebarSelection else { return nil }
        return contexts.first { $0.id == id }
    }

    func kind(_ id: String) -> ContextKind? {
        kinds.first { $0.id == id }
    }

    @MainActor
    func loadContexts() async {
        await perform {
            contexts = try await store.contexts()
            kinds = try await store.kinds()
            roles = try await store.roles()
            relationTypes = try await store.relationTypes()
            archiveStates = try await store.archiveStates()
            allLinks = try await store.allLinks()
            allRelations = try await store.allRelations()
            collections = try await store.collections()
            collectionMembers = try await store.collectionMembers()
            collectionRelations = try await store.collectionRelations()
        }
        revision += 1
        await loadContextDetail()
    }

    @MainActor
    @discardableResult
    func createContext(kindID: String, title: String, parentID: String? = nil, select: Bool = true) async -> ContextItem? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        var created: ContextItem?
        await perform { created = try await store.createContext(kindID: kindID, title: title, parentID: parentID) }
        await loadContexts()
        if select, let created { sidebarSelection = .context(created.id) }
        return created
    }

    @MainActor
    func updateContext(_ item: ContextItem) async {
        let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        await perform { try await store.updateContext(id: item.id, title: title, statusID: item.status.id) }
        await loadContexts()
    }

    @MainActor
    func deleteContext(_ item: ContextItem) async {
        await perform { try await store.deleteContext(id: item.id) }
        if selectedContext?.id == item.id { sidebarSelection = activeWorkspaceID.map { .workspace($0) } }
        await loadContexts()
    }

    /// Links every item to every listed context. An item may belong to any number of contexts.
    @MainActor
    func link(assetIDs: [String], to contextIDs: [String], role roleID: String) async {
        await perform {
            for contextID in contextIDs {
                try await store.link(assetIDs: assetIDs, to: contextID, role: roleID)
            }
        }
        await loadContexts()
    }

    @MainActor
    func unlink(_ link: AssetLink) async {
        await perform { try await store.unlink(id: link.id) }
        await loadContexts()
    }

    @MainActor
    func relateSelected(typeID: String, to targetID: String) async {
        guard let source = selectedContext, source.id != targetID else { return }
        await perform { try await store.relate(source.id, typeID: typeID, targetID) }
        await loadContexts()
    }

    @MainActor
    func unrelate(_ relation: ContextRelation) async {
        await perform { try await store.unrelate(id: relation.id) }
        await loadContexts()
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

    func files(matching query: String, limit: Int = 30) -> [FileNode] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard needle.count >= 2 else { return [] }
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
        var created: CollectionItem?
        await perform { created = try await store.createCollection(name: name, description: description, parentID: parentID) }
        await loadContexts()
        if select, let created { sidebarSelection = .collection(created.id) }
        return created
    }

    @MainActor
    func updateCollection(_ item: CollectionItem) async {
        await perform { try await store.updateCollection(id: item.id, name: item.name, description: item.description) }
        await loadContexts()
    }

    @MainActor
    func deleteCollection(_ id: String) async {
        await perform { try await store.deleteCollection(id: id) }
        if case .collection(let selected) = sidebarSelection, selected == id {
            sidebarSelection = activeWorkspaceID.map { .workspace($0) }
        }
        await loadContexts()
    }

    @MainActor
    func addToCollection(_ collectionID: String, contexts: [String] = [], assets: [String] = [], descendants: Bool = false) async {
        let assets = expanding(assets, descendants: descendants)
        guard !contexts.isEmpty || !assets.isEmpty else { return }
        await perform { try await store.addCollectionMembers(collectionID: collectionID, contexts: contexts, assets: assets) }
        await loadContexts()
    }

    @MainActor
    func removeFromCollection(_ collectionID: String, kind: CollectionMemberKind, memberID: String) async {
        await perform { try await store.removeCollectionMember(collectionID: collectionID, kind: kind, memberID: memberID) }
        await loadContexts()
    }

    @MainActor
    func relateCollections(_ sourceID: String, typeID: String, to targetID: String) async {
        guard sourceID != targetID else { return }
        await perform { try await store.relateCollections(sourceID, typeID: typeID, targetID) }
        await loadContexts()
    }

    @MainActor
    func setContextIcon(_ id: String, symbol: String, image: Data?) async {
        guard image == nil || (image?.count ?? 0) <= 500_000 else {
            actionError = "iconTooLarge"
            return
        }
        await perform { try await store.setContextIcon(id: id, symbol: symbol, image: image) }
        await loadContexts()
    }

    @MainActor
    func setCollectionIcon(_ id: String, symbol: String, image: Data?) async {
        guard image == nil || (image?.count ?? 0) <= 500_000 else {
            actionError = "iconTooLarge"
            return
        }
        await perform { try await store.setCollectionIcon(id: id, symbol: symbol, image: image) }
        await loadContexts()
    }

    func relateAssets(_ sourceID: String, typeID: String, to targetID: String) async {
        guard sourceID != targetID else { return }
        await perform { try await store.relateAssets(sourceID, typeID: typeID, targetID) }
        await loadContexts()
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
        await perform { try await store.setMetadata(owner, ownerID, key: key, value: value) }
        await loadContextDetail()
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

    // MARK: - Managing kinds, roles and relation types

    @MainActor
    @discardableResult
    func createKind(en: String, tr: String, symbol: String) async -> String? {
        guard Bilingual.make(en: en, tr: tr) != nil else { return nil }
        var id: String?
        let color = Self.kindPalette[kinds.count % Self.kindPalette.count]
        await perform { id = try await store.createKind(name: en, nameTR: tr, symbol: Self.nonEmpty(symbol) ?? "circle", color: color) }
        await loadContexts()
        return id
    }

    @MainActor
    func updateKind(_ kind: ContextKind) async {
        guard Bilingual.make(en: kind.name, tr: kind.nameTR) != nil else { return }
        await perform {
            try await store.updateKind(
                id: kind.id, name: kind.name, nameTR: kind.nameTR,
                symbol: Self.nonEmpty(kind.symbol) ?? "circle", color: kind.color
            )
        }
        await loadContexts()
    }

    /// Colors handed to new kinds in turn; any can be changed afterwards.
    static let kindPalette = ["#E5735A", "#E0A43C", "#4FA3E0", "#9A7BEA", "#4DB38A", "#D9669B", "#5BB8B0", "#B08A5A"]

    @MainActor
    func deleteKind(_ kind: ContextKind) async {
        await perform { try await store.deleteKind(id: kind.id) }
        await loadContexts()
    }

    @MainActor
    func addStatus(to kind: ContextKind, en: String, tr: String, isClosed: Bool) async {
        guard Bilingual.make(en: en, tr: tr) != nil else { return }
        await perform { try await store.addStatus(kindID: kind.id, name: en, nameTR: tr, isClosed: isClosed) }
        await loadContexts()
    }

    @MainActor
    func updateStatus(_ status: ContextStatus) async {
        guard Bilingual.make(en: status.name, tr: status.nameTR) != nil else { return }
        await perform { try await store.updateStatus(status) }
        await loadContexts()
    }

    @MainActor
    func deleteStatus(_ status: ContextStatus) async {
        await perform { try await store.deleteStatus(id: status.id) }
        await loadContexts()
    }

    @MainActor
    func moveStatus(_ status: ContextStatus, by offset: Int) async {
        guard var ids = kind(status.kindID)?.statuses.map(\.id),
              let index = ids.firstIndex(of: status.id),
              ids.indices.contains(index + offset) else { return }
        ids.swapAt(index, index + offset)
        await perform { try await store.reorderStatuses(ids) }
        await loadContexts()
    }

    @MainActor
    @discardableResult
    func createRole(en: String, tr: String, archiveBehavior: ArchiveBehavior) async -> Role? {
        guard Bilingual.make(en: en, tr: tr) != nil else { return nil }
        var role: Role?
        await perform { role = try await store.createRole(name: en, nameTR: tr, archiveBehavior: archiveBehavior) }
        await loadContexts()
        return role
    }

    @MainActor
    func updateRole(_ role: Role) async {
        guard Bilingual.make(en: role.name, tr: role.nameTR) != nil else { return }
        await perform { try await store.updateRole(role) }
        await loadContexts()
    }

    @MainActor
    func deleteRole(_ role: Role) async {
        await perform { try await store.deleteRole(id: role.id) }
        await loadContexts()
    }

    @MainActor
    func createRelationType(label: String, labelTR: String, inverse: String, inverseTR: String) async {
        guard Bilingual.make(en: label, tr: labelTR) != nil else { return }
        await perform {
            try await store.createRelationType(label: label, labelTR: labelTR, inverseLabel: inverse, inverseTR: inverseTR)
        }
        await loadContexts()
    }

    @MainActor
    func updateRelationType(_ type: RelationType) async {
        guard Bilingual.make(en: type.label, tr: type.labelTR) != nil,
              Bilingual.make(en: type.inverseLabel, tr: type.inverseLabelTR) != nil else { return }
        await perform { try await store.updateRelationType(type) }
        await loadContexts()
    }

    @MainActor
    func deleteRelationType(_ type: RelationType) async {
        await perform { try await store.deleteRelationType(id: type.id) }
        await loadContexts()
    }

    // MARK: - Private

    @MainActor
    private func loadContextDetail() async {
        guard let context = selectedContext else {
            contextDetail = nil
            return
        }
        await perform {
            contextDetail = ContextDetail(
                links: try await store.links(inContext: context.id),
                relations: try await store.relations(of: context.id),
                metadata: try await store.metadata(.context, context.id)
            )
        }
    }

    func collection(_ id: String) -> CollectionItem? {
        collections.first { $0.id == id }
    }

    /// Sidebar tree. A context with a parent sits under that parent. A root context sits under each set it belongs to, or at the root when it belongs to none.
    func structureBranches() -> [StructureBranch] {
        let setsByParent = Dictionary(grouping: collections, by: { $0.parentID ?? "" })
        let contextsByParent = Dictionary(grouping: contexts, by: { $0.parentID ?? "" })
        let membersBySet = Dictionary(grouping: collectionMembers, by: \.collectionID)
        var contextByID: [String: ContextItem] = [:]
        for item in contexts { contextByID[item.id] = item }
        let contextsInASet = Set(collectionMembers.filter { $0.kind == .context }.map(\.memberID))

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
                kind: .collection(set.id), title: set.name, symbol: set.iconSymbol.isEmpty ? "square.stack" : set.iconSymbol,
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
        switch selection {
        case .collection(let id):
            return collectionEntries(id)
        case .context(let id):
            return contextEntries(id)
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
                for child in contexts where child.parentID == id { walk(child.id) }
            }
            walk(id)
            return ids
        case .collection(let id):
            var ids = Set(collectionMembers.filter { $0.collectionID == id && $0.kind == .context }.map(\.memberID))
            var pending = Array(ids)
            while let current = pending.popLast() {
                for child in contexts where child.parentID == current && ids.insert(child.id).inserted {
                    pending.append(child.id)
                }
            }
            return ids
        }
    }

    private func collectionEntries(_ id: String) -> [BrowseEntry] {
        var entries: [BrowseEntry] = collections.filter { $0.parentID == id }.map { .collection($0) }
        let members = collectionMembers.filter { $0.collectionID == id }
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

    private func contextEntries(_ id: String) -> [BrowseEntry] {
        var entries: [BrowseEntry] = contexts.filter { $0.parentID == id }.map { .context($0) }
        var seen = Set<String>()
        for link in allLinks where link.context.id == id && seen.insert(link.asset.id).inserted {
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
