import AppIntents
import Foundation

/// Foreground on every supported macOS. `supportedModes` replaces `openAppWhenRun` from macOS 26.
/// Each intent repeats these properties on the type itself. The metadata extractor does not
/// record values that exist only on this protocol, and Siri then treats the action as background.
protocol ForegroundIntent: AppIntent {}

extension ForegroundIntent {
    static var openAppWhenRun: Bool { true }
}

@available(macOS 26.0, *)
extension ForegroundIntent {
    static var supportedModes: IntentModes { .foreground(.immediate) }
}

// MARK: - Open

/// Siri runs an open action when the intent declares the system open schema.
@available(macOS 27.0, *)
@AppIntent(schema: .system.open)
struct OpenContextIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Context"
    static let description = IntentDescription("Opens a context in contextera.")

    @Parameter(title: "Context", requestValueDialog: "Which context?")
    var target: ContextEntity

    init() {}
    init(target: ContextEntity) { self.target = target }

    @MainActor
    func perform() async throws -> some IntentResult {
        let model = try await IntentRuntime.shared.preparedModel()
        guard model.contextState.contexts.contains(where: { $0.id == target.id }) else { throw IntentFailure.missing }
        model.sidebarSelection = .context(target.id)
        return .result()
    }
}

@available(macOS 27.0, *)
@AppIntent(schema: .system.open)
struct OpenCollectionIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Set"
    static let description = IntentDescription("Opens a set in contextera.")

    @Parameter(title: "Set", requestValueDialog: "Which set?")
    var target: CollectionEntity

    init() {}
    init(target: CollectionEntity) { self.target = target }

    @MainActor
    func perform() async throws -> some IntentResult {
        let model = try await IntentRuntime.shared.preparedModel()
        guard model.collectionState.item(target.id) != nil else { throw IntentFailure.missing }
        model.sidebarSelection = .collection(target.id)
        return .result()
    }
}

@available(macOS 27.0, *)
@AppIntent(schema: .system.open)
struct OpenWorkspaceIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Workspace"
    static let description = IntentDescription("Opens a workspace in contextera.")

    @Parameter(title: "Workspace", requestValueDialog: "Which workspace?")
    var target: WorkspaceEntity

    init() {}
    init(target: WorkspaceEntity) { self.target = target }

    @MainActor
    func perform() async throws -> some IntentResult {
        let model = try await IntentRuntime.shared.preparedModel()
        guard model.workspaces.contains(where: { $0.id == target.id }) else { throw IntentFailure.missing }
        model.sidebarSelection = .workspace(target.id)
        return .result()
    }
}

@available(macOS 27.0, *)
@AppIntent(schema: .system.open)
struct OpenAssetIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open File"
    static let description = IntentDescription("Shows a file in its workspace.")

    @Parameter(title: "File", requestValueDialog: "Which file?")
    var target: AssetEntity

    init() {}
    init(target: AssetEntity) { self.target = target }

    @MainActor
    func perform() async throws -> some IntentResult {
        let model = try await IntentRuntime.shared.preparedModel()
        await model.revealAsset(target.id)
        if model.actionError != nil { throw IntentFailure.missing }
        return .result()
    }
}

// MARK: - Create

struct CreateContextIntent: AppIntent, ForegroundIntent {
    static let title: LocalizedStringResource = "Create Context"
    static let description = IntentDescription("Creates a context and opens it.")
    static let openAppWhenRun = true
    @available(macOS 26.0, *)
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Title", requestValueDialog: "What should the context be called?")
    var titleText: String

    @Parameter(title: "Kind")
    var kind: ContextKindEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Create context \(\.$titleText)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<ContextEntity> {
        let name = titleText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw IntentFailure.emptyName }
        let model = try await IntentRuntime.shared.preparedModel()
        let kindID = kind?.id ?? model.contextState.kinds.first?.id
        guard let kindID else { throw IntentFailure.noKind }
        guard let created = await model.createContext(kindID: kindID, title: name) else { throw IntentFailure.missing }
        return .result(value: ContextEntity(created, language: model.language))
    }
}

struct CreateCollectionIntent: AppIntent, ForegroundIntent {
    static let title: LocalizedStringResource = "Create Set"
    static let description = IntentDescription("Creates a set and opens it.")
    static let openAppWhenRun = true
    @available(macOS 26.0, *)
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Name", requestValueDialog: "What should the set be called?")
    var name: String

    @Parameter(title: "Description")
    var detail: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Create set \(\.$name)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<CollectionEntity> {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw IntentFailure.emptyName }
        let model = try await IntentRuntime.shared.preparedModel()
        guard let created = await model.createCollection(name: trimmed, description: detail ?? "") else {
            throw IntentFailure.missing
        }
        return .result(value: CollectionEntity(created))
    }
}

// MARK: - Find and arrange

struct FindAssetIntent: AppIntent, ForegroundIntent {
    static let title: LocalizedStringResource = "Find File"
    static let description = IntentDescription("Finds files by name. One match is opened.")
    static let openAppWhenRun = true
    @available(macOS 26.0, *)
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Name", requestValueDialog: "Which file?")
    var query: String

    static var parameterSummary: some ParameterSummary {
        Summary("Find \(\.$query)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[AssetEntity]> {
        let model = try await IntentRuntime.shared.preparedModel()
        let hits = await model.searchObjects(name: query, collectionID: nil, contextID: nil, excluding: nil)
        let entities = hits.map(AssetEntity.init)
        if entities.count == 1 {
            await model.revealAsset(entities[0].id)
        }
        return .result(value: entities)
    }
}

enum LibraryView: String, AppEnum {
    case form
    case tree
    case graph

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "View")
    static let caseDisplayRepresentations: [LibraryView: DisplayRepresentation] = [
        .form: "Form",
        .tree: "Tree",
        .graph: "Graph",
    ]

    var appView: AppView {
        switch self {
        case .form: .form
        case .tree: .tree
        case .graph: .graph
        }
    }
}

struct SwitchViewIntent: AppIntent, ForegroundIntent {
    static let title: LocalizedStringResource = "Switch View"
    static let description = IntentDescription("Shows the current place as a form, a tree, or a graph.")
    static let openAppWhenRun = true
    @available(macOS 26.0, *)
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "View", requestValueDialog: "Which view?")
    var view: LibraryView

    static var parameterSummary: some ParameterSummary {
        Summary("Show \(\.$view)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let model = try await IntentRuntime.shared.preparedModel()
        model.currentView = view.appView
        return .result()
    }
}

// MARK: - Connect

struct LinkAssetIntent: AppIntent, ForegroundIntent {
    static let title: LocalizedStringResource = "Link File to Context"
    static let description = IntentDescription("Gives a file a role in a context.")
    static let openAppWhenRun = true
    @available(macOS 26.0, *)
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "File")
    var asset: AssetEntity

    @Parameter(title: "Context")
    var context: ContextEntity

    @Parameter(title: "Role")
    var role: RoleEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Link \(\.$asset) to \(\.$context)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let model = try await IntentRuntime.shared.preparedModel()
        let roleID = role?.id ?? model.contextState.roles.first?.id
        guard let roleID else { throw IntentFailure.noRole }
        await model.contextState.link(assetIDs: [asset.id], to: [context.id], role: roleID)
        let linked = model.contextState.allLinks.contains { $0.asset.id == asset.id && $0.context.id == context.id }
        guard linked else { throw IntentFailure.missing }
        return .result()
    }
}

struct AddToCollectionIntent: AppIntent, ForegroundIntent {
    static let title: LocalizedStringResource = "Add to Set"
    static let description = IntentDescription("Adds a file or a context to a set.")
    static let openAppWhenRun = true
    @available(macOS 26.0, *)
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Set")
    var collection: CollectionEntity

    @Parameter(title: "File")
    var asset: AssetEntity?

    @Parameter(title: "Context")
    var context: ContextEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Add to \(\.$collection)")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard asset != nil || context != nil else { throw IntentFailure.missing }
        let model = try await IntentRuntime.shared.preparedModel()
        guard model.collectionState.item(collection.id) != nil else { throw IntentFailure.missing }
        await model.collectionState.add(
            collectionID: collection.id,
            contexts: context.map { [$0.id] } ?? [],
            assets: asset.map { [$0.id] } ?? []
        )
        let members = model.collectionState.members
        if let asset, !members.contains(where: { $0.collectionID == collection.id && $0.memberID == asset.id }) {
            throw IntentFailure.missing
        }
        if let context, !members.contains(where: { $0.collectionID == collection.id && $0.memberID == context.id }) {
            throw IntentFailure.missing
        }
        return .result()
    }
}
