import Combine
import Foundation

/// Feature templates and the values attached to one owner. Templates are few, so they stay in memory.
/// Values are loaded for the owner on screen, not for every file.
final class FeatureCatalog: ObservableObject {
    @Published private(set) var templates: [FeatureTemplate] = []
    /// Template names per owner, keyed `ownerType|id`.
    @Published private(set) var labels: [String: Bilingual] = [:]
    /// Bumped when templates or their values change, so an open editor can reload that owner.
    @Published private(set) var revision = 0
    var report: ((String) -> Void)?

    private let store: AssetStore

    init(store: AssetStore) {
        self.store = store
    }

    @MainActor
    func reload() async {
        do {
            templates = try await store.featureTemplates()
            labels = try await store.featureLabels()
            revision += 1
        } catch { report?(String(describing: error)) }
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
    func delete(_ id: String, removeUses: Bool = false) async {
        await run { try await store.deleteFeatureTemplate(id: id, removeUses: removeUses) }
    }

    @MainActor
    func deleteField(_ id: String) async {
        await run { try await store.deleteFeatureField(id: id) }
    }

    @MainActor
    func templatePlacements(_ id: String) async -> [FeaturePlacement] {
        (try? await store.featureTemplatePlacements(id)) ?? []
    }

    @MainActor
    func fieldPlacements(_ id: String) async -> [FeaturePlacement] {
        (try? await store.featureFieldPlacements(id)) ?? []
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
    func assign(_ templateID: String, to owner: FeatureOwner, ownerID: String, includesContents: Bool = false) async {
        await run { try await store.assignFeatureTemplate(templateID, to: owner, ownerID: ownerID, includesContents: includesContents) }
    }

    func setIncludesContents(_ on: Bool, owner: FeatureOwner, ownerID: String) async {
        await run { try await store.setFeatureIncludesContents(on, owner: owner, ownerID: ownerID) }
    }

    /// Adds the template to each target. A target's own templates and filled values are left as they are.
    func spread(_ templateID: String, from sourceID: String, to targets: [String]) async {
        guard !targets.isEmpty else { return }
        await run { try await store.spreadFeatureTemplate(templateID, from: sourceID, to: targets) }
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
            labels = try await store.featureLabels()
            revision += 1
        } catch {
            report?(String(describing: error))
        }
    }
}
