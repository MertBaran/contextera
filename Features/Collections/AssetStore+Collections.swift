import Foundation

extension AssetStore {

    func collections() throws -> [CollectionItem] {
        try query("SELECT id, name, description, parent_id, icon_symbol, icon_image FROM collection ORDER BY position, name") {
            CollectionItem(
                id: Self.text($0, 0) ?? "",
                name: Self.text($0, 1) ?? "",
                description: Self.text($0, 2) ?? "",
                parentID: Self.text($0, 3),
                iconSymbol: Self.text($0, 4) ?? "",
                iconImage: Self.blob($0, 5)
            )
        }
    }

    func createCollection(name: String, description: String, parentID: String?) throws -> CollectionItem {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw AssetStoreError.rejected("emptyName") }
        if let parentID { try assertCollectionParent(id: nil, parentID: parentID) }
        let id = UUID().uuidString
        let position = try count("SELECT COALESCE(MAX(position), -1) + 1 FROM collection WHERE parent_id IS ?", parentID)
        try execute(
            "INSERT INTO collection(id, name, description, parent_id, position) VALUES(?, ?, ?, ?, ?)",
            id, name, description.trimmingCharacters(in: .whitespacesAndNewlines), parentID, position
        )
        return CollectionItem(id: id, name: name, description: description.trimmingCharacters(in: .whitespacesAndNewlines), parentID: parentID)
    }

    func setCollectionIcon(id: String, symbol: String, image: Data?) throws {
        try execute("UPDATE collection SET icon_symbol = ?, icon_image = ? WHERE id = ?", symbol, image, id)
    }

    func updateCollection(id: String, name: String, description: String) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw AssetStoreError.rejected("emptyName") }
        try execute(
            "UPDATE collection SET name = ?, description = ? WHERE id = ?",
            name, description.trimmingCharacters(in: .whitespacesAndNewlines), id
        )
    }

    /// Child sets move up to the deleted set's parent. Contexts and files stay; only the membership goes.
    func deleteCollection(id: String) throws {
        try transaction {
            let parentRows = try query("SELECT parent_id FROM collection WHERE id = ?", id) { Self.text($0, 0) }
            let parent = parentRows.first ?? nil
            try execute("UPDATE collection SET parent_id = ? WHERE parent_id = ?", parent, id)
            try execute("DELETE FROM collection WHERE id = ?", id)
        }
    }

    func collectionMembers() throws -> [CollectionMember] {
        let contexts = try query("""
            SELECT m.collection_id, m.member_id, c.title
            FROM collection_member m JOIN context c ON c.id = m.member_id
            WHERE m.member_type = 'context'
            ORDER BY m.position
            """) {
            CollectionMember(
                collectionID: Self.text($0, 0) ?? "", kind: .context, memberID: Self.text($0, 1) ?? "",
                name: Self.text($0, 2) ?? "", path: ""
            )
        }
        let assets = try query("""
            SELECT m.collection_id, m.member_id, a.name, a.path
            FROM collection_member m JOIN asset a ON a.id = m.member_id
            WHERE m.member_type = 'asset'
            ORDER BY m.position
            """) {
            CollectionMember(
                collectionID: Self.text($0, 0) ?? "", kind: .asset, memberID: Self.text($0, 1) ?? "",
                name: Self.text($0, 2) ?? "", path: Self.text($0, 3) ?? ""
            )
        }
        return contexts + assets
    }

    func addCollectionMembers(collectionID: String, contexts: [String], assets: [String]) throws {
        try transaction {
            var position = try count(
                "SELECT COALESCE(MAX(position), -1) + 1 FROM collection_member WHERE collection_id = ?",
                collectionID
            )
            for id in contexts {
                try execute(
                    "INSERT OR IGNORE INTO collection_member(collection_id, member_type, member_id, position) VALUES(?, 'context', ?, ?)",
                    collectionID, id, position
                )
                position += 1
            }
            for id in assets {
                try execute(
                    "INSERT OR IGNORE INTO collection_member(collection_id, member_type, member_id, position) VALUES(?, 'asset', ?, ?)",
                    collectionID, id, position
                )
                position += 1
            }
        }
    }

    func removeCollectionMember(collectionID: String, kind: CollectionMemberKind, memberID: String) throws {
        try execute(
            "DELETE FROM collection_member WHERE collection_id = ? AND member_type = ? AND member_id = ?",
            collectionID, kind.rawValue, memberID
        )
    }

    func relateCollections(_ sourceID: String, typeID: String, _ targetID: String) throws {
        if sourceID == targetID { throw AssetStoreError.rejected("sameEnd") }
        try execute(
            "INSERT OR IGNORE INTO collection_link(id, source_id, target_id, type, created_at) VALUES(?, ?, ?, ?, ?)",
            UUID().uuidString, sourceID, targetID, typeID, Date().timeIntervalSince1970
        )
    }

    func collectionRelations() throws -> [CollectionEdge] {
        try query("""
            SELECT l.id, l.source_id, l.target_id, t.label, t.label_tr
            FROM collection_link l JOIN relation_type t ON t.id = l.type
            """) {
            CollectionEdge(
                id: Self.text($0, 0) ?? "", sourceID: Self.text($0, 1) ?? "", targetID: Self.text($0, 2) ?? "",
                label: Self.text($0, 3) ?? "", labelTR: Self.text($0, 4) ?? ""
            )
        }
    }

    private func assertCollectionParent(id: String?, parentID: String) throws {
        if id == parentID { throw AssetStoreError.rejected("collectionCycle") }
        var current: String? = parentID
        var seen = Set<String>()
        while let node = current {
            if node == id { throw AssetStoreError.rejected("collectionCycle") }
            if !seen.insert(node).inserted { break }
            let rows = try query("SELECT parent_id FROM collection WHERE id = ?", node) { Self.text($0, 0) }
            guard let row = rows.first else { break }
            current = row
        }
    }
}
