import Foundation

extension AssetStore {

    // MARK: - Contexts

    /// Columns: id, kind id, kind name, symbol, title, status id, status name, closed, created_at, color, kind name_tr, status name_tr.
    private static let contextColumns = "c.id, c.kind, k.name, k.symbol, c.title, s.id, s.name, s.closed, c.created_at, k.color, k.name_tr, s.name_tr, c.parent_id, c.icon_symbol, c.icon_image"
    private static let contextColumnCount: Int32 = 15
    private static let contextJoins = "JOIN context_kind k ON k.id = c.kind JOIN context_status s ON s.id = c.status"

    private static func contextItem(_ stmt: OpaquePointer, from i: Int32) -> ContextItem {
        let kindID = text(stmt, i + 1) ?? ""
        return ContextItem(
            id: text(stmt, i) ?? "",
            kindID: kindID,
            kindName: text(stmt, i + 2) ?? "",
            kindNameTR: text(stmt, i + 10) ?? "",
            symbol: text(stmt, i + 3) ?? "circle",
            title: text(stmt, i + 4) ?? "",
            status: ContextStatus(
                id: text(stmt, i + 5) ?? "", kindID: kindID, name: text(stmt, i + 6) ?? "",
                nameTR: text(stmt, i + 11) ?? "", isClosed: int(stmt, i + 7) != 0
            ),
            createdAt: Date(timeIntervalSince1970: double(stmt, i + 8) ?? 0),
            color: text(stmt, i + 9) ?? ContextKind.defaultColor,
            parentID: text(stmt, i + 12),
            iconSymbol: text(stmt, i + 13) ?? "",
            iconImage: blob(stmt, i + 14)
        )
    }

    func contexts() throws -> [ContextItem] {
        try query("SELECT \(Self.contextColumns) FROM context c \(Self.contextJoins) ORDER BY c.created_at DESC") {
            Self.contextItem($0, from: 0)
        }
    }

    func createContext(kindID: String, title: String, parentID: String? = nil) throws -> ContextItem {
        guard let initial = try statuses(ofKind: kindID).first else {
            throw AssetStoreError.rejected("kindNoStatus")
        }
        if let parentID { try assertContextParent(id: nil, parentID: parentID) }
        let id = UUID().uuidString
        try execute(
            "INSERT INTO context(id, kind, title, status, created_at, parent_id) VALUES(?, ?, ?, ?, ?, ?)",
            id, kindID, title, initial.id, Date().timeIntervalSince1970, parentID
        )
        let created = try query("SELECT \(Self.contextColumns) FROM context c \(Self.contextJoins) WHERE c.id = ?", id) {
            Self.contextItem($0, from: 0)
        }
        guard let item = created.first else {
            throw AssetStoreError.rejected("contextUnreadable")
        }
        return item
    }

    func setContextIcon(id: String, symbol: String, image: Data?) throws {
        try execute("UPDATE context SET icon_symbol = ?, icon_image = ? WHERE id = ?", symbol, image, id)
    }

    func updateContext(id: String, title: String, statusID: String) throws {
        try execute("UPDATE context SET title = ?, status = ? WHERE id = ?", title, statusID, id)
    }

    /// Moves a context under another, or to the root when `parentID` is nil. Refuses a cycle.
    func setContextParent(id: String, parentID: String?) throws {
        if let parentID { try assertContextParent(id: id, parentID: parentID) }
        try execute("UPDATE context SET parent_id = ? WHERE id = ?", parentID, id)
    }

    private func assertContextParent(id: String?, parentID: String) throws {
        if id == parentID { throw AssetStoreError.rejected("contextCycle") }
        var current: String? = parentID
        var seen = Set<String>()
        while let node = current {
            if node == id { throw AssetStoreError.rejected("contextCycle") }
            if !seen.insert(node).inserted { break }
            let rows = try query("SELECT parent_id FROM context WHERE id = ?", node) { Self.text($0, 0) }
            guard let row = rows.first else { break }
            current = row
        }
    }

    func deleteContext(id: String) throws {
        try transaction {
            try execute("DELETE FROM metadata WHERE owner_type = ? AND owner_id = ?", MetadataOwner.context.rawValue, id)
            try deleteFeatureOwner(.context, id)
            try execute("DELETE FROM context WHERE id = ?", id)
        }
    }

    // MARK: - Kinds and statuses

    func kinds() throws -> [ContextKind] {
        let statuses = try query("SELECT id, kind_id, name, name_tr, closed FROM context_status ORDER BY position") {
            ContextStatus(
                id: Self.text($0, 0) ?? "", kindID: Self.text($0, 1) ?? "", name: Self.text($0, 2) ?? "",
                nameTR: Self.text($0, 3) ?? "", isClosed: Self.int($0, 4) != 0
            )
        }
        let byKind = Dictionary(grouping: statuses, by: { $0.kindID })
        return try query("SELECT id, name, name_tr, symbol, color FROM context_kind ORDER BY position, name") {
            let id = Self.text($0, 0) ?? ""
            return ContextKind(
                id: id, name: Self.text($0, 1) ?? "", nameTR: Self.text($0, 2) ?? "", symbol: Self.text($0, 3) ?? "circle",
                color: Self.text($0, 4) ?? ContextKind.defaultColor, statuses: byKind[id] ?? []
            )
        }
    }

    /// New kinds start with an open and a closed status so they are usable right away.
    /// An empty Turkish name copies the English one, and the other way around.
    func createKind(name: String, nameTR: String = "", symbol: String, color: String = ContextKind.defaultColor) throws -> String {
        guard let names = Bilingual.make(en: name, tr: nameTR) else {
            throw AssetStoreError.rejected("emptyName")
        }
        let id = UUID().uuidString
        try transaction {
            let position = try count("SELECT COALESCE(MAX(position) + 1, 0) FROM context_kind")
            try execute(
                "INSERT INTO context_kind(id, name, name_tr, symbol, color, position) VALUES(?, ?, ?, ?, ?, ?)",
                id, names.en, names.tr, symbol, color, position
            )
            try execute(
                "INSERT INTO context_status(id, kind_id, name, name_tr, closed, position) VALUES(?, ?, 'Open', 'Açık', 0, 0)",
                UUID().uuidString, id
            )
            try execute(
                "INSERT INTO context_status(id, kind_id, name, name_tr, closed, position) VALUES(?, ?, 'Closed', 'Kapalı', 1, 1)",
                UUID().uuidString, id
            )
        }
        return id
    }

    func updateKind(id: String, name: String, nameTR: String = "", symbol: String, color: String) throws {
        guard let names = Bilingual.make(en: name, tr: nameTR) else {
            throw AssetStoreError.rejected("emptyName")
        }
        try execute(
            "UPDATE context_kind SET name = ?, name_tr = ?, symbol = ?, color = ? WHERE id = ?",
            names.en, names.tr, symbol, color, id
        )
    }

    func deleteKind(id: String) throws {
        let used = try count("SELECT COUNT(*) FROM context WHERE kind = ?", id)
        guard used == 0 else {
            throw AssetStoreError.rejected("kindInUse|\(used)")
        }
        let statusIDs = try query("SELECT id FROM context_status WHERE kind_id = ?", id) { Self.text($0, 0) ?? "" }
        try transaction {
            try deleteFeatureOwner(.kind, id)
            for statusID in statusIDs { try deleteFeatureOwner(.status, statusID) }
            try execute("DELETE FROM context_kind WHERE id = ?", id)
        }
    }

    func statuses(ofKind kindID: String) throws -> [ContextStatus] {
        try query("SELECT id, kind_id, name, name_tr, closed FROM context_status WHERE kind_id = ? ORDER BY position", kindID) {
            ContextStatus(
                id: Self.text($0, 0) ?? "", kindID: Self.text($0, 1) ?? "", name: Self.text($0, 2) ?? "",
                nameTR: Self.text($0, 3) ?? "", isClosed: Self.int($0, 4) != 0
            )
        }
    }

    func addStatus(kindID: String, name: String, nameTR: String = "", isClosed: Bool) throws {
        guard let names = Bilingual.make(en: name, tr: nameTR) else {
            throw AssetStoreError.rejected("emptyName")
        }
        let position = try count("SELECT COALESCE(MAX(position) + 1, 0) FROM context_status WHERE kind_id = ?", kindID)
        try execute(
            "INSERT INTO context_status(id, kind_id, name, name_tr, closed, position) VALUES(?, ?, ?, ?, ?, ?)",
            UUID().uuidString, kindID, names.en, names.tr, isClosed, position
        )
    }

    func updateStatus(_ status: ContextStatus) throws {
        guard let names = Bilingual.make(en: status.name, tr: status.nameTR) else {
            throw AssetStoreError.rejected("emptyName")
        }
        try execute(
            "UPDATE context_status SET name = ?, name_tr = ?, closed = ? WHERE id = ?",
            names.en, names.tr, status.isClosed, status.id
        )
    }

    func deleteStatus(id: String) throws {
        let used = try count("SELECT COUNT(*) FROM context WHERE status = ?", id)
        guard used == 0 else {
            throw AssetStoreError.rejected("statusInUse|\(used)")
        }
        let siblings = try count("SELECT COUNT(*) FROM context_status WHERE kind_id = (SELECT kind_id FROM context_status WHERE id = ?)", id)
        guard siblings > 1 else {
            throw AssetStoreError.rejected("lastStatus")
        }
        try transaction {
            try deleteFeatureOwner(.status, id)
            try execute("DELETE FROM context_status WHERE id = ?", id)
        }
    }

    /// `ids` is the full new order for one kind; the first becomes the initial status.
    func reorderStatuses(_ ids: [String]) throws {
        try transaction {
            for (position, id) in ids.enumerated() {
                try execute("UPDATE context_status SET position = ? WHERE id = ?", position, id)
            }
        }
    }

    // MARK: - Roles

    func roles() throws -> [Role] {
        try query("SELECT id, name, name_tr, archive_behavior FROM role ORDER BY built_in DESC, name") {
            Role(
                id: Self.text($0, 0) ?? "",
                name: Self.text($0, 1) ?? "",
                nameTR: Self.text($0, 2) ?? "",
                archiveBehavior: ArchiveBehavior(rawValue: Self.text($0, 3) ?? "") ?? .follow
            )
        }
    }

    func createRole(name: String, nameTR: String = "", archiveBehavior: ArchiveBehavior) throws -> Role {
        guard let names = Bilingual.make(en: name, tr: nameTR) else {
            throw AssetStoreError.rejected("emptyName")
        }
        let role = Role(id: UUID().uuidString, name: names.en, nameTR: names.tr, archiveBehavior: archiveBehavior)
        try execute(
            "INSERT INTO role(id, name, name_tr, archive_behavior) VALUES(?, ?, ?, ?)",
            role.id, names.en, names.tr, archiveBehavior.rawValue
        )
        return role
    }

    func updateRole(_ role: Role) throws {
        guard let names = Bilingual.make(en: role.name, tr: role.nameTR) else {
            throw AssetStoreError.rejected("emptyName")
        }
        try execute(
            "UPDATE role SET name = ?, name_tr = ?, archive_behavior = ? WHERE id = ?",
            names.en, names.tr, role.archiveBehavior.rawValue, role.id
        )
    }

    func deleteRole(id: String) throws {
        let used = try count("SELECT COUNT(*) FROM asset_link WHERE role_id = ?", id)
        guard used == 0 else {
            throw AssetStoreError.rejected("roleInUse|\(used)")
        }
        try transaction {
            try deleteFeatureOwner(.role, id)
            try execute("DELETE FROM role WHERE id = ?", id)
        }
    }

    // MARK: - Relation types

    func relationTypes() throws -> [RelationType] {
        try query("SELECT id, label, label_tr, inverse_label, inverse_tr FROM relation_type ORDER BY label") {
            RelationType(
                id: Self.text($0, 0) ?? "",
                label: Self.text($0, 1) ?? "",
                labelTR: Self.text($0, 2) ?? "",
                inverseLabel: Self.text($0, 3) ?? "",
                inverseLabelTR: Self.text($0, 4) ?? ""
            )
        }
    }

    func createRelationType(label: String, labelTR: String = "", inverseLabel: String, inverseTR: String = "") throws {
        guard let labels = Bilingual.make(en: label, tr: labelTR) else {
            throw AssetStoreError.rejected("emptyName")
        }
        let inverse = Bilingual.make(en: inverseLabel, tr: inverseTR) ?? labels
        try execute(
            "INSERT INTO relation_type(id, label, label_tr, inverse_label, inverse_tr) VALUES(?, ?, ?, ?, ?)",
            UUID().uuidString, labels.en, labels.tr, inverse.en, inverse.tr
        )
    }

    func updateRelationType(_ type: RelationType) throws {
        guard let labels = Bilingual.make(en: type.label, tr: type.labelTR),
              let inverse = Bilingual.make(en: type.inverseLabel, tr: type.inverseLabelTR) else {
            throw AssetStoreError.rejected("emptyName")
        }
        try execute(
            "UPDATE relation_type SET label = ?, label_tr = ?, inverse_label = ?, inverse_tr = ? WHERE id = ?",
            labels.en, labels.tr, inverse.en, inverse.tr, type.id
        )
    }

    func deleteRelationType(id: String) throws {
        let used = try count("SELECT COUNT(*) FROM context_link WHERE type = ?", id)
        guard used == 0 else {
            throw AssetStoreError.rejected("relationInUse|\(used)")
        }
        try transaction {
            try deleteFeatureOwner(.relation, id)
            try execute("DELETE FROM relation_type WHERE id = ?", id)
        }
    }

    // MARK: - Asset links

    /// Linking the same asset to the same context in the same role twice is a no-op.
    func link(assetIDs: [String], to contextID: String, role roleID: String) throws {
        try transaction {
            for assetID in assetIDs {
                try execute(
                    "INSERT OR IGNORE INTO asset_link(id, asset_id, context_id, role_id, created_at) VALUES(?, ?, ?, ?, ?)",
                    UUID().uuidString, assetID, contextID, roleID, Date().timeIntervalSince1970
                )
            }
        }
    }

    func unlink(id: String) throws {
        try execute("DELETE FROM asset_link WHERE id = ?", id)
    }

    func links(inContext contextID: String) throws -> [AssetLink] {
        try links(where: "l.context_id = ?", contextID)
    }

    func links(ofAsset assetID: String) throws -> [AssetLink] {
        try links(where: "l.asset_id = ?", assetID)
    }

    func allLinks() throws -> [AssetLink] {
        try links(where: "1 = 1", nil)
    }

    private func links(where condition: String, _ id: String?) throws -> [AssetLink] {
        try query("""
            SELECT l.id, \(Self.assetColumns), \(Self.contextColumns), r.id, r.name, r.archive_behavior, r.name_tr
            FROM asset_link l
            JOIN asset a ON a.id = l.asset_id
            JOIN context c ON c.id = l.context_id
            \(Self.contextJoins)
            JOIN role r ON r.id = l.role_id
            WHERE \(condition)
            ORDER BY r.built_in DESC, r.name, a.name
            """, id) { stmt in
            let contextAt = 1 + Self.assetColumnCount
            let roleAt = contextAt + Self.contextColumnCount
            return AssetLink(
                id: Self.text(stmt, 0) ?? "",
                asset: Self.assetNode(stmt, from: 1),
                context: Self.contextItem(stmt, from: contextAt),
                role: Role(
                    id: Self.text(stmt, roleAt) ?? "",
                    name: Self.text(stmt, roleAt + 1) ?? "",
                    nameTR: Self.text(stmt, roleAt + 3) ?? "",
                    archiveBehavior: ArchiveBehavior(rawValue: Self.text(stmt, roleAt + 2) ?? "") ?? .follow
                )
            )
        }
    }

    /// Archive state for every asset that has at least one link. Unlisted assets are `.unlinked`.
    func archiveStates() throws -> [String: ArchiveState] {
        let rows = try query("""
            SELECT l.asset_id, s.closed, r.archive_behavior
            FROM asset_link l
            JOIN context c ON c.id = l.context_id
            JOIN context_status s ON s.id = c.status
            JOIN role r ON r.id = l.role_id
            """) { stmt in
            (
                assetID: Self.text(stmt, 0) ?? "",
                closed: Self.int(stmt, 1) != 0,
                behavior: ArchiveBehavior(rawValue: Self.text(stmt, 2) ?? "") ?? .follow
            )
        }
        return Dictionary(grouping: rows, by: { $0.assetID }).mapValues { links in
            ArchiveState.of(links: links.map { (contextClosed: $0.closed, behavior: $0.behavior) })
        }
    }

    // MARK: - Context relations

    func relate(_ sourceID: String, typeID: String, _ targetID: String) throws {
        try execute(
            "INSERT OR IGNORE INTO context_link(id, source_id, target_id, type, created_at) VALUES(?, ?, ?, ?, ?)",
            UUID().uuidString, sourceID, targetID, typeID, Date().timeIntervalSince1970
        )
    }

    func unrelate(id: String) throws {
        try execute("DELETE FROM context_link WHERE id = ?", id)
    }

    func relations(of contextID: String) throws -> [ContextRelation] {
        try query("""
            SELECT l.id, t.id, t.label, t.inverse_label, l.source_id = ?1, t.label_tr, t.inverse_tr, \(Self.contextColumns)
            FROM context_link l
            JOIN relation_type t ON t.id = l.type
            JOIN context c ON c.id = CASE WHEN l.source_id = ?1 THEN l.target_id ELSE l.source_id END
            \(Self.contextJoins)
            WHERE l.source_id = ?1 OR l.target_id = ?1
            ORDER BY l.created_at
            """, contextID) { stmt in
            ContextRelation(
                id: Self.text(stmt, 0) ?? "",
                type: RelationType(
                    id: Self.text(stmt, 1) ?? "",
                    label: Self.text(stmt, 2) ?? "",
                    labelTR: Self.text(stmt, 5) ?? "",
                    inverseLabel: Self.text(stmt, 3) ?? "",
                    inverseLabelTR: Self.text(stmt, 6) ?? ""
                ),
                other: Self.contextItem(stmt, from: 7),
                isOutgoing: Self.int(stmt, 4) != 0
            )
        }
    }

    func allRelations() throws -> [ContextEdge] {
        try query("""
            SELECT l.id, l.source_id, l.target_id, t.label, t.label_tr
            FROM context_link l JOIN relation_type t ON t.id = l.type
            """) {
            ContextEdge(
                id: Self.text($0, 0) ?? "", sourceID: Self.text($0, 1) ?? "", targetID: Self.text($0, 2) ?? "",
                label: Self.text($0, 3) ?? "", labelTR: Self.text($0, 4) ?? ""
            )
        }
    }

    // MARK: - File relations

    func relateAssets(_ sourceID: String, typeID: String, _ targetID: String, note: String = "") throws {
        if sourceID == targetID { throw AssetStoreError.rejected("sameEnd") }
        let note = String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(4000))
        try execute(
            """
            INSERT INTO asset_relation(id, source_id, target_id, type, created_at, note) VALUES(?, ?, ?, ?, ?, ?)
            ON CONFLICT(source_id, target_id, type) DO UPDATE SET note = excluded.note
            """,
            UUID().uuidString, sourceID, targetID, typeID, Date().timeIntervalSince1970, note
        )
    }

    func unrelateAssets(id: String) throws {
        try execute("DELETE FROM asset_relation WHERE id = ?", id)
    }

    /// A short label list for each file that has a file-to-file relation, for the tree column.
    func assetRelationLabels() throws -> [String: Bilingual] {
        let rows = try query("""
            SELECT l.source_id, l.target_id, t.label, t.label_tr, t.inverse_label, t.inverse_tr, sa.name, ta.name
            FROM asset_relation l
            JOIN relation_type t ON t.id = l.type
            JOIN asset sa ON sa.id = l.source_id
            JOIN asset ta ON ta.id = l.target_id
            """) {
            (
                Self.text($0, 0) ?? "", Self.text($0, 1) ?? "",
                Self.text($0, 2) ?? "", Self.text($0, 3) ?? "",
                Self.text($0, 4) ?? "", Self.text($0, 5) ?? "",
                Self.text($0, 6) ?? "", Self.text($0, 7) ?? ""
            )
        }
        var result: [String: Bilingual] = [:]
        func append(_ id: String, en: String, tr: String) {
            var current = result[id] ?? Bilingual(en: "", tr: "")
            current.en = current.en.isEmpty ? en : current.en + ", " + en
            current.tr = current.tr.isEmpty ? tr : current.tr + ", " + tr
            result[id] = current
        }
        for (source, target, label, labelTR, inverse, inverseTR, sourceName, targetName) in rows {
            let forwardTR = labelTR.isEmpty ? label : labelTR
            let backTR = inverseTR.isEmpty ? inverse : inverseTR
            append(source, en: "\(label) \(targetName)", tr: "\(forwardTR) \(targetName)")
            append(target, en: "\(inverse) \(sourceName)", tr: "\(backTR) \(sourceName)")
        }
        return result
    }

    func assetRelations(of assetID: String) throws -> [AssetRelation] {
        try query("""
            SELECT l.id, t.id, t.label, t.inverse_label, t.label_tr, t.inverse_tr,
                   l.source_id = ?1, a.id, a.name, l.note
            FROM asset_relation l
            JOIN relation_type t ON t.id = l.type
            JOIN asset a ON a.id = CASE WHEN l.source_id = ?1 THEN l.target_id ELSE l.source_id END
            WHERE l.source_id = ?1 OR l.target_id = ?1
            ORDER BY l.created_at
            """, assetID) { stmt in
            AssetRelation(
                id: Self.text(stmt, 0) ?? "",
                type: RelationType(
                    id: Self.text(stmt, 1) ?? "",
                    label: Self.text(stmt, 2) ?? "",
                    labelTR: Self.text(stmt, 4) ?? "",
                    inverseLabel: Self.text(stmt, 3) ?? "",
                    inverseLabelTR: Self.text(stmt, 5) ?? ""
                ),
                otherID: Self.text(stmt, 7) ?? "",
                otherName: Self.text(stmt, 8) ?? "",
                isOutgoing: Self.int(stmt, 6) != 0,
                note: Self.text(stmt, 9) ?? ""
            )
        }
    }

    // MARK: - Metadata

    func metadata(_ owner: MetadataOwner, _ ownerID: String) throws -> [MetadataEntry] {
        try query("SELECT key, value FROM metadata WHERE owner_type = ? AND owner_id = ? ORDER BY key", owner.rawValue, ownerID) {
            MetadataEntry(key: Self.text($0, 0) ?? "", value: Self.text($0, 1) ?? "")
        }
    }

    /// `value == nil` removes the key.
    func setMetadata(_ owner: MetadataOwner, _ ownerID: String, key: String, value: String?) throws {
        if let value {
            try execute("""
                INSERT INTO metadata(owner_type, owner_id, key, value) VALUES(?, ?, ?, ?)
                ON CONFLICT(owner_type, owner_id, key) DO UPDATE SET value = excluded.value
                """, owner.rawValue, ownerID, key, value)
        } else {
            try execute("DELETE FROM metadata WHERE owner_type = ? AND owner_id = ? AND key = ?", owner.rawValue, ownerID, key)
        }
    }
}
