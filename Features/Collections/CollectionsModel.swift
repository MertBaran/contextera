import Combine
import Foundation

/// Sets, their members, and the relations between sets.
/// A set edit reloads this slice only.
final class CollectionsModel: ObservableObject {
    @Published private(set) var collections: [CollectionItem] = []
    @Published private(set) var members: [CollectionMember] = []
    @Published private(set) var relations: [CollectionEdge] = []
    /// Bumped when this slice is reloaded, so the set browser and the graph can redraw.
    @Published private(set) var revision = 0

    var report: ((String) -> Void)?
    var onCommit: (@MainActor (MutationFeedback.Kind) -> Void)?

    private let store: AssetStore

    init(store: AssetStore) {
        self.store = store
    }

    func item(_ id: String) -> CollectionItem? {
        collections.first { $0.id == id }
    }

    @MainActor
    func reload() async {
        await perform {
            collections = try await store.collections()
            members = try await store.collectionMembers()
            relations = try await store.collectionRelations()
        }
        revision += 1
    }

    /// Member names follow the file index. Set rows and relation labels do not.
    @MainActor
    func reloadMembers() async {
        await perform { members = try await store.collectionMembers() }
        revision += 1
    }

    @discardableResult
    @MainActor
    func create(name: String, description: String, parentID: String? = nil) async -> CollectionItem? {
        var created: CollectionItem?
        await perform {
            created = try await store.createCollection(name: name, description: description, parentID: parentID)
            onCommit?(.collectionCreated)
        }
        await reload()
        return created
    }

    @MainActor
    func update(_ item: CollectionItem) async {
        await perform {
            try await store.updateCollection(id: item.id, name: item.name, description: item.description)
            onCommit?(.saved)
        }
        await reload()
    }

    @MainActor
    func delete(_ id: String) async {
        await perform { try await store.deleteCollection(id: id) }
        await reload()
    }

    @MainActor
    func add(collectionID: String, contexts: [String], assets: [String]) async {
        guard !contexts.isEmpty || !assets.isEmpty else { return }
        await perform {
            try await store.addCollectionMembers(collectionID: collectionID, contexts: contexts, assets: assets)
            onCommit?(.connected)
        }
        await reload()
    }

    @MainActor
    func remove(collectionID: String, kind: CollectionMemberKind, memberID: String) async {
        await perform { try await store.removeCollectionMember(collectionID: collectionID, kind: kind, memberID: memberID) }
        await reload()
    }

    @MainActor
    func relate(_ sourceID: String, typeID: String, to targetID: String) async {
        guard sourceID != targetID else { return }
        await perform {
            try await store.relateCollections(sourceID, typeID: typeID, targetID)
            onCommit?(.connected)
        }
        await reload()
    }

    @MainActor
    func setIcon(_ id: String, symbol: String, image: Data?) async {
        guard image == nil || (image?.count ?? 0) <= 500_000 else {
            report?("iconTooLarge")
            return
        }
        await perform {
            try await store.setCollectionIcon(id: id, symbol: symbol, image: image)
            onCommit?(.saved)
        }
        await reload()
    }

    @MainActor
    private func perform(_ body: @MainActor () async throws -> Void) async {
        do { try await body() }
        catch { report?(String(describing: error)) }
    }
}
