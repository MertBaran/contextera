import Combine
import Foundation

/// Contexts, kinds, roles, relation types, and the file links that hang off them.
/// A change here reloads this slice only. Sets and feature labels stay where they are.
final class ContextsModel: ObservableObject {
    @Published private(set) var contexts: [ContextItem] = []
    @Published private(set) var kinds: [ContextKind] = []
    @Published private(set) var roles: [Role] = []
    @Published private(set) var relationTypes: [RelationType] = []
    @Published private(set) var archiveStates: [String: ArchiveState] = [:]
    @Published private(set) var allLinks: [AssetLink] = []
    @Published private(set) var linksByAsset: [String: [AssetLink]] = [:]
    @Published private(set) var allRelations: [ContextEdge] = []
    @Published private(set) var assetRelationLabels: [String: Bilingual] = [:]
    /// Bumped when this slice is reloaded, so a context screen can refetch its own detail.
    @Published private(set) var revision = 0

    var report: ((String) -> Void)?
    var onCommit: (@MainActor (MutationFeedback.Kind) -> Void)?
    /// Context titles and relation labels are copied onto sets. The app model refreshes sets from here.
    var refreshCollections: (() async -> Void)?

    private let store: AssetStore

    init(store: AssetStore) {
        self.store = store
    }

    func kind(_ id: String) -> ContextKind? {
        kinds.first { $0.id == id }
    }

    @MainActor
    func reload() async {
        await perform {
            contexts = try await store.contexts()
            kinds = try await store.kinds()
            roles = try await store.roles()
            relationTypes = try await store.relationTypes()
            archiveStates = try await store.archiveStates()
            storeLinks(try await store.allLinks())
            allRelations = try await store.allRelations()
            assetRelationLabels = try await store.assetRelationLabels()
        }
        revision += 1
    }

    /// File names inside links and file-to-file labels. Kinds and roles are left alone.
    @MainActor
    func reloadFileFacts() async {
        await perform {
            storeLinks(try await store.allLinks())
            assetRelationLabels = try await store.assetRelationLabels()
        }
        revision += 1
    }

    @discardableResult
    @MainActor
    func createContext(kindID: String, title: String, parentID: String? = nil) async -> ContextItem? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        var created: ContextItem?
        await perform {
            created = try await store.createContext(kindID: kindID, title: title, parentID: parentID)
            onCommit?(.contextCreated)
        }
        await reload()
        return created
    }

    @MainActor
    func updateContext(_ item: ContextItem) async {
        let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        await perform {
            try await store.updateContext(id: item.id, title: title, statusID: item.status.id)
            onCommit?(.saved)
        }
        await reload()
        await refreshCollections?()
    }

    @MainActor
    func deleteContext(_ id: String) async {
        await perform { try await store.deleteContext(id: id) }
        await reload()
        await refreshCollections?()
    }

    @MainActor
    func link(assetIDs: [String], to contextIDs: [String], role roleID: String) async {
        await perform {
            for contextID in contextIDs {
                try await store.link(assetIDs: assetIDs, to: contextID, role: roleID)
            }
            if !assetIDs.isEmpty && !contextIDs.isEmpty { onCommit?(.connected) }
        }
        await reloadLinks()
    }

    @MainActor
    func unlink(_ link: AssetLink) async {
        await perform { try await store.unlink(id: link.id) }
        await reloadLinks()
    }

    @MainActor
    func relate(_ sourceID: String, typeID: String, to targetID: String) async {
        guard sourceID != targetID else { return }
        await perform {
            try await store.relate(sourceID, typeID: typeID, targetID)
            onCommit?(.connected)
        }
        await reloadLinks()
    }

    @MainActor
    func unrelate(_ relation: ContextRelation) async {
        await perform { try await store.unrelate(id: relation.id) }
        await reloadLinks()
    }

    @MainActor
    func relateAssets(_ sourceID: String, typeID: String, to targetID: String, note: String = "") async {
        guard sourceID != targetID else { return }
        await perform {
            try await store.relateAssets(sourceID, typeID: typeID, targetID, note: note)
            onCommit?(.connected)
        }
        await perform { assetRelationLabels = try await store.assetRelationLabels() }
        revision += 1
    }

    @MainActor
    func setIcon(_ id: String, symbol: String, image: Data?) async {
        guard image == nil || (image?.count ?? 0) <= 500_000 else {
            report?("iconTooLarge")
            return
        }
        await perform {
            try await store.setContextIcon(id: id, symbol: symbol, image: image)
            onCommit?(.saved)
        }
        await reload()
    }

    @discardableResult
    @MainActor
    func createKind(en: String, tr: String, symbol: String) async -> String? {
        guard Bilingual.make(en: en, tr: tr) != nil else { return nil }
        var id: String?
        let color = Self.kindPalette[kinds.count % Self.kindPalette.count]
        await perform {
            id = try await store.createKind(name: en, nameTR: tr, symbol: Self.nonEmpty(symbol) ?? "circle", color: color)
        }
        await reload()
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
        await reload()
    }

    @MainActor
    func deleteKind(_ kind: ContextKind) async {
        await perform { try await store.deleteKind(id: kind.id) }
        await reload()
    }

    @MainActor
    func addStatus(to kind: ContextKind, en: String, tr: String, isClosed: Bool) async {
        guard Bilingual.make(en: en, tr: tr) != nil else { return }
        await perform { try await store.addStatus(kindID: kind.id, name: en, nameTR: tr, isClosed: isClosed) }
        await reload()
    }

    @MainActor
    func updateStatus(_ status: ContextStatus) async {
        guard Bilingual.make(en: status.name, tr: status.nameTR) != nil else { return }
        await perform { try await store.updateStatus(status) }
        await reload()
    }

    @MainActor
    func deleteStatus(_ status: ContextStatus) async {
        await perform { try await store.deleteStatus(id: status.id) }
        await reload()
    }

    @MainActor
    func moveStatus(_ status: ContextStatus, by offset: Int) async {
        guard var ids = kind(status.kindID)?.statuses.map(\.id),
              let index = ids.firstIndex(of: status.id),
              ids.indices.contains(index + offset) else { return }
        ids.swapAt(index, index + offset)
        await perform { try await store.reorderStatuses(ids) }
        await reload()
    }

    @discardableResult
    @MainActor
    func createRole(en: String, tr: String, archiveBehavior: ArchiveBehavior) async -> Role? {
        guard Bilingual.make(en: en, tr: tr) != nil else { return nil }
        var role: Role?
        await perform { role = try await store.createRole(name: en, nameTR: tr, archiveBehavior: archiveBehavior) }
        await reload()
        return role
    }

    @MainActor
    func updateRole(_ role: Role) async {
        guard Bilingual.make(en: role.name, tr: role.nameTR) != nil else { return }
        await perform { try await store.updateRole(role) }
        await reload()
    }

    @MainActor
    func deleteRole(_ role: Role) async {
        await perform { try await store.deleteRole(id: role.id) }
        await reload()
    }

    @MainActor
    func createRelationType(label: String, labelTR: String, inverse: String, inverseTR: String) async {
        guard Bilingual.make(en: label, tr: labelTR) != nil else { return }
        await perform {
            try await store.createRelationType(label: label, labelTR: labelTR, inverseLabel: inverse, inverseTR: inverseTR)
        }
        await reload()
        await refreshCollections?()
    }

    @MainActor
    func updateRelationType(_ type: RelationType) async {
        guard Bilingual.make(en: type.label, tr: type.labelTR) != nil,
              Bilingual.make(en: type.inverseLabel, tr: type.inverseLabelTR) != nil else { return }
        await perform { try await store.updateRelationType(type) }
        await reload()
        await refreshCollections?()
    }

    @MainActor
    func deleteRelationType(_ type: RelationType) async {
        await perform { try await store.deleteRelationType(id: type.id) }
        await reload()
        await refreshCollections?()
    }

    @MainActor
    private func reloadLinks() async {
        await perform {
            archiveStates = try await store.archiveStates()
            storeLinks(try await store.allLinks())
            allRelations = try await store.allRelations()
        }
        revision += 1
    }

    private func storeLinks(_ links: [AssetLink]) {
        allLinks = links
        linksByAsset = Dictionary(grouping: links, by: \.asset.id)
    }

    @MainActor
    private func perform(_ body: @MainActor () async throws -> Void) async {
        do { try await body() }
        catch { report?(String(describing: error)) }
    }

    private static let kindPalette = ["#E5735A", "#E0A43C", "#4FA3E0", "#9A7BEA", "#4DB38A", "#D9669B", "#5BB8B0", "#B08A5A"]

    private static func nonEmpty(_ string: String) -> String? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
