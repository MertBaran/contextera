import AppIntents
import SwiftUI

extension View {
    /// Tells Siri which library item this view is showing, so "this" can resolve to it.
    func siriEntity<Entity: AppEntity>(_ type: Entity.Type, id: String) -> some View where Entity.ID == String {
        appEntityIdentifier(EntityIdentifier(for: type, identifier: id))
    }

    @ViewBuilder
    func siriBrowseEntry(_ entry: BrowseEntry) -> some View {
        switch entry {
        case .collection(let item):
            siriEntity(CollectionEntity.self, id: item.id)
        case .context(let item):
            siriEntity(ContextEntity.self, id: item.id)
        case .file(let node):
            siriEntity(AssetEntity.self, id: node.id)
        }
    }
}
