import AppIntents
import Combine
import CoreSpotlight
import Foundation

/// The live app, shared by every Siri action and entity query.
/// Intents never open a second store: they ask this runtime, which starts the same `AppModel` the window uses.
///
/// Adding a capability later:
/// 1. Give the new record an `AppEntity` and a query in `LibraryEntities`.
/// 2. If the set is small, donate it from `refreshIndex()`. If it is large, answer with `EntityStringQuery` only.
/// 3. Add an `AppIntent` that calls `AppModel`. Put it in App Shortcuts only while the provider stays at ten.
/// 4. Mark the matching view with `siriEntity` so Siri can refer to what is on screen.
@MainActor
final class IntentRuntime: ObservableObject {
    static let shared = IntentRuntime()

    private(set) var model: AppModel?
    private var bags = Set<AnyCancellable>()
    private var refreshTask: Task<Void, Never>?
    private var donatedShortcuts = ""
    private var indexedContexts = Set<String>()
    private var indexedCollections = Set<String>()
    private var indexedWorkspaces = Set<String>()

    private init() {}

    /// Binds the window's model. Safe to call once, when the app starts.
    func attach(_ model: AppModel) {
        guard self.model !== model else { return }
        self.model = model
        AppDependencyManager.shared.add(dependency: model)
        bags.removeAll()
        model.contextState.$revision
            .dropFirst()
            .sink { [weak self] _ in self?.scheduleRefresh() }
            .store(in: &bags)
        model.collectionState.$revision
            .dropFirst()
            .sink { [weak self] _ in self?.scheduleRefresh() }
            .store(in: &bags)
    }

    /// Starts the library if Siri arrived before the window did, then returns the live model.
    func preparedModel() async throws -> AppModel {
        guard let model else { throw IntentFailure.notReady }
        await model.start()
        return model
    }

    var language: AppLanguage {
        model?.language ?? .system
    }

    /// Tests and UI checks must not write the user's Spotlight index.
    private var indexesSpotlight: Bool {
        let args = CommandLine.arguments
        if args.contains("--uitest") { return false }
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return false }
        return true
    }

    private func scheduleRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            await self?.refreshIndex()
        }
    }

    /// Donates contexts, sets, and workspaces. Files stay out of the index and are found by name.
    func refreshIndex() async {
        guard let model else { return }
        donateShortcuts(model)
        guard indexesSpotlight else { return }

        let contexts = model.contextState.contexts.map { ContextEntity($0, language: model.language) }
        let collections = model.collectionState.collections.map { CollectionEntity($0) }
        let workspaces = model.workspaces.map { WorkspaceEntity($0) }
        do {
            indexedContexts = try await replace(contexts, previous: indexedContexts, index: "contextera.contexts", type: ContextEntity.self)
            indexedCollections = try await replace(collections, previous: indexedCollections, index: "contextera.collections", type: CollectionEntity.self)
            indexedWorkspaces = try await replace(workspaces, previous: indexedWorkspaces, index: "contextera.workspaces", type: WorkspaceEntity.self)
        } catch {
            // Spotlight donation is for Siri lookup. A refused index must not replace a user-facing action error.
        }
    }

    /// Shortcut parameters are donated only when the visible names change. Repeating the same donation hits the system quota.
    private func donateShortcuts(_ model: AppModel) {
        let signature = (
            model.contextState.contexts.map { "\($0.id):\($0.title)" }
            + model.collectionState.collections.map { "\($0.id):\($0.name)" }
            + model.workspaces.map { "\($0.id):\($0.name)" }
        ).joined(separator: "|")
        guard signature != donatedShortcuts else { return }
        donatedShortcuts = signature
        if #available(macOS 27.0, *) {
            ContexteraShortcuts.updateAppShortcutParameters()
        }
    }

    private func replace<Entity: IndexedEntity>(
        _ entities: [Entity],
        previous: Set<String>,
        index name: String,
        type: Entity.Type
    ) async throws -> Set<String> where Entity.ID == String {
        let index = CSSearchableIndex(name: name)
        let current = Set(entities.map(\.id))
        let stale = previous.subtracting(current)
        if !stale.isEmpty {
            try await index.deleteAppEntities(identifiedBy: Array(stale), ofType: type)
        }
        if !entities.isEmpty {
            try await index.indexAppEntities(entities)
        }
        return current
    }
}
