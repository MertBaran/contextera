import Combine
import Foundation

/// Feature templates and the values attached to one owner. Templates are few, so they stay in memory.
/// Values are loaded for the owner on screen, not for every file.
final class FeatureCatalog: ObservableObject {
    @Published private(set) var templates: [FeatureTemplate] = []
    /// Tells `AppModel` that a template changed, so open editors can reload.
    var onChanged: (@MainActor () -> Void)?
    var report: ((String) -> Void)?

    private let store: AssetStore

    init(store: AssetStore) {
        self.store = store
    }

    @MainActor
    func reload() async {
        do { templates = try await store.featureTemplates() }
        catch { report?(String(describing: error)) }
    }

    @MainActor
    func create(en: String, tr: String) async -> String? {
        guard Bilingual.make(en: en, tr: tr) != nil else { return nil }
        var id: String?
        await run { id = try await store.createFeatureTemplate(name: en, nameTR: tr) }
        return id
    }

    @MainActor
    func save(_ template: FeatureTemplate) async {
        await run { try await store.saveFeatureTemplate(template) }
    }

    @MainActor
    func delete(_ id: String) async {
        await run { try await store.deleteFeatureTemplate(id: id) }
    }

    @MainActor
    func assignments(_ owner: FeatureOwner, _ ownerID: String) async -> [FeatureAssignment] {
        do { return try await store.featureAssignments(owner, ownerID) }
        catch {
            report?(String(describing: error))
            return []
        }
    }

    @MainActor
    func assign(_ templateID: String, to owner: FeatureOwner, ownerID: String) async {
        await run { try await store.assignFeatureTemplate(templateID, to: owner, ownerID: ownerID) }
    }

    @MainActor
    func setValues(_ values: [String: String], owner: FeatureOwner, ownerID: String, templateID: String) async {
        await run { try await store.setFeatureValues(values, owner: owner, ownerID: ownerID, templateID: templateID) }
    }

    @MainActor
    func unassign(_ templateID: String, from owner: FeatureOwner, ownerID: String) async {
        await run { try await store.unassignFeatureTemplate(templateID, from: owner, ownerID: ownerID) }
    }

    @MainActor
    private func run(_ body: () async throws -> Void) async {
        do {
            try await body()
            templates = try await store.featureTemplates()
            onChanged?()
        } catch {
            report?(String(describing: error))
        }
    }
}
