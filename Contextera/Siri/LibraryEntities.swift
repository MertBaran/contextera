import AppIntents
import CoreSpotlight
import Foundation

// MARK: - Context

struct ContextEntity: AppEntity, IndexedEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Context")
    static let defaultQuery = ContextQuery()

    var id: String
    var title: String
    var kindName: String
    var statusName: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: "\(kindName) · \(statusName)")
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = defaultAttributeSet
        attributes.title = title
        attributes.contentDescription = "\(kindName), \(statusName)"
        attributes.keywords = [title, kindName, statusName]
        return attributes
    }

    init(_ item: ContextItem, language: AppLanguage) {
        id = item.id
        title = item.title
        kindName = language.pick(en: item.kindName, tr: item.kindNameTR)
        statusName = language.pick(en: item.status.name, tr: item.status.nameTR)
    }
}

struct ContextQuery: EntityStringQuery, EnumerableEntityQuery {
    func entities(for identifiers: [String]) async throws -> [ContextEntity] {
        let model = try await IntentRuntime.shared.preparedModel()
        return identifiers.compactMap { id in
            model.contextState.contexts.first { $0.id == id }.map { ContextEntity($0, language: model.language) }
        }
    }

    func entities(matching string: String) async throws -> [ContextEntity] {
        let needle = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = try await allEntities()
        guard !needle.isEmpty else { return all }
        return matches(all, needle: needle) { [$0.title, $0.kindName] }
    }

    func suggestedEntities() async throws -> [ContextEntity] {
        try await allEntities()
    }

    func allEntities() async throws -> [ContextEntity] {
        let model = try await IntentRuntime.shared.preparedModel()
        return model.contextState.contexts.map { ContextEntity($0, language: model.language) }
    }
}

@available(macOS 27.0, *)
extension ContextQuery: IndexedEntityQuery {
    func reindexEntities(for identifiers: [String], indexDescription: CSSearchableIndexDescription) async throws {
        let found = try await entities(for: identifiers)
        try await CSSearchableIndex(name: "contextera.contexts").indexAppEntities(found)
    }

    func reindexAllEntities(indexDescription: CSSearchableIndexDescription) async throws {
        try await CSSearchableIndex(name: "contextera.contexts").indexAppEntities(try await allEntities())
    }
}

// MARK: - Set

struct CollectionEntity: AppEntity, IndexedEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Set")
    static let defaultQuery = CollectionQuery()

    var id: String
    var name: String
    var detail: String

    var displayRepresentation: DisplayRepresentation {
        if detail.isEmpty {
            return DisplayRepresentation(title: "\(name)")
        }
        return DisplayRepresentation(title: "\(name)", subtitle: "\(detail)")
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = defaultAttributeSet
        attributes.title = name
        attributes.contentDescription = detail
        attributes.keywords = [name]
        return attributes
    }

    init(_ item: CollectionItem) {
        id = item.id
        name = item.name
        detail = item.description
    }
}

struct CollectionQuery: EntityStringQuery, EnumerableEntityQuery {
    func entities(for identifiers: [String]) async throws -> [CollectionEntity] {
        let model = try await IntentRuntime.shared.preparedModel()
        return identifiers.compactMap { id in model.collectionState.item(id).map(CollectionEntity.init) }
    }

    func entities(matching string: String) async throws -> [CollectionEntity] {
        let needle = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = try await allEntities()
        guard !needle.isEmpty else { return all }
        return matches(all, needle: needle) { [$0.name, $0.detail] }
    }

    func suggestedEntities() async throws -> [CollectionEntity] { try await allEntities() }

    func allEntities() async throws -> [CollectionEntity] {
        let model = try await IntentRuntime.shared.preparedModel()
        return model.collectionState.collections.map(CollectionEntity.init)
    }
}

@available(macOS 27.0, *)
extension CollectionQuery: IndexedEntityQuery {
    func reindexEntities(for identifiers: [String], indexDescription: CSSearchableIndexDescription) async throws {
        try await CSSearchableIndex(name: "contextera.collections").indexAppEntities(try await entities(for: identifiers))
    }

    func reindexAllEntities(indexDescription: CSSearchableIndexDescription) async throws {
        try await CSSearchableIndex(name: "contextera.collections").indexAppEntities(try await allEntities())
    }
}

// MARK: - Workspace

struct WorkspaceEntity: AppEntity, IndexedEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Workspace")
    static let defaultQuery = WorkspaceQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = defaultAttributeSet
        attributes.title = name
        attributes.keywords = [name]
        return attributes
    }

    init(_ workspace: Workspace) {
        id = workspace.id
        name = workspace.name
    }
}

struct WorkspaceQuery: EntityStringQuery, EnumerableEntityQuery {
    func entities(for identifiers: [String]) async throws -> [WorkspaceEntity] {
        let model = try await IntentRuntime.shared.preparedModel()
        return identifiers.compactMap { id in model.workspaces.first { $0.id == id }.map(WorkspaceEntity.init) }
    }

    func entities(matching string: String) async throws -> [WorkspaceEntity] {
        let needle = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = try await allEntities()
        guard !needle.isEmpty else { return all }
        return matches(all, needle: needle) { [$0.name] }
    }

    func suggestedEntities() async throws -> [WorkspaceEntity] { try await allEntities() }

    func allEntities() async throws -> [WorkspaceEntity] {
        let model = try await IntentRuntime.shared.preparedModel()
        return model.workspaces.map(WorkspaceEntity.init)
    }
}

@available(macOS 27.0, *)
extension WorkspaceQuery: IndexedEntityQuery {
    func reindexEntities(for identifiers: [String], indexDescription: CSSearchableIndexDescription) async throws {
        try await CSSearchableIndex(name: "contextera.workspaces").indexAppEntities(try await entities(for: identifiers))
    }

    func reindexAllEntities(indexDescription: CSSearchableIndexDescription) async throws {
        try await CSSearchableIndex(name: "contextera.workspaces").indexAppEntities(try await allEntities())
    }
}

// MARK: - File

/// Files are not donated to Spotlight. A library can hold hundreds of thousands of them,
/// so Siri asks by name and the query uses the same search the app already runs.
struct AssetEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "File")
    static let defaultQuery = AssetQuery()

    var id: String
    var name: String
    var path: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(path)")
    }

    init(_ node: FileNode) {
        id = node.id
        name = node.name
        path = node.path
    }
}

struct AssetQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [AssetEntity] {
        let model = try await IntentRuntime.shared.preparedModel()
        var found: [AssetEntity] = []
        for id in identifiers {
            if let node = await model.storedAsset(id) {
                found.append(AssetEntity(node))
            }
        }
        return found
    }

    func entities(matching string: String) async throws -> [AssetEntity] {
        let model = try await IntentRuntime.shared.preparedModel()
        let hits = await model.searchObjects(name: string, collectionID: nil, contextID: nil, excluding: nil)
        return hits.map(AssetEntity.init)
    }

    func suggestedEntities() async throws -> [AssetEntity] { [] }
}

// MARK: - Kind and role

struct ContextKindEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Context Kind")
    static let defaultQuery = ContextKindQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(_ kind: ContextKind, language: AppLanguage) {
        id = kind.id
        name = language.pick(en: kind.name, tr: kind.nameTR)
    }
}

struct ContextKindQuery: EntityStringQuery, EnumerableEntityQuery {
    func entities(for identifiers: [String]) async throws -> [ContextKindEntity] {
        try await allEntities().filter { identifiers.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [ContextKindEntity] {
        let needle = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = try await allEntities()
        guard !needle.isEmpty else { return all }
        return matches(all, needle: needle) { [$0.name] }
    }

    func suggestedEntities() async throws -> [ContextKindEntity] { try await allEntities() }

    func allEntities() async throws -> [ContextKindEntity] {
        let model = try await IntentRuntime.shared.preparedModel()
        return model.contextState.kinds.map { ContextKindEntity($0, language: model.language) }
    }
}

struct RoleEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Role")
    static let defaultQuery = RoleQuery()

    var id: String
    var name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(_ role: Role, language: AppLanguage) {
        id = role.id
        name = language.pick(en: role.name, tr: role.nameTR)
    }
}

struct RoleQuery: EntityStringQuery, EnumerableEntityQuery {
    func entities(for identifiers: [String]) async throws -> [RoleEntity] {
        try await allEntities().filter { identifiers.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [RoleEntity] {
        let needle = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = try await allEntities()
        guard !needle.isEmpty else { return all }
        return matches(all, needle: needle) { [$0.name] }
    }

    func suggestedEntities() async throws -> [RoleEntity] { try await allEntities() }

    func allEntities() async throws -> [RoleEntity] {
        let model = try await IntentRuntime.shared.preparedModel()
        return model.contextState.roles.map { RoleEntity($0, language: model.language) }
    }
}

/// An exact title wins. “Base” then resolves to Base even when another name only contains that word.
private func matches<Item>(_ items: [Item], needle: String, fields: (Item) -> [String]) -> [Item] {
    let exact = items.filter { item in
        fields(item).contains {
            $0.compare(needle, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) == .orderedSame
        }
    }
    if !exact.isEmpty { return exact }
    return items.filter { item in
        fields(item).contains { $0.localizedStandardContains(needle) }
    }
}
