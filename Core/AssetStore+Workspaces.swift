import Foundation

extension AssetStore {
    private static let workspaceColumns = "id, name, path, bookmark, event_id, device_uuid, item_count, scan_seconds"

    func workspaces() throws -> [Workspace] {
        try query("SELECT \(Self.workspaceColumns) FROM workspace ORDER BY position, name") { stmt in
            Workspace(
                id: Self.text(stmt, 0) ?? "",
                name: Self.text(stmt, 1) ?? "",
                path: Self.text(stmt, 2) ?? "",
                bookmark: Self.blob(stmt, 3),
                eventID: Self.optionalInt(stmt, 4).map { UInt64(bitPattern: $0) },
                deviceUUID: Self.text(stmt, 5),
                itemCount: Self.optionalInt(stmt, 6).map { Int($0) },
                scanSeconds: Self.double(stmt, 7)
            )
        }
    }

    /// Rejects folders that are, contain, or sit inside an existing workspace.
    func addWorkspace(path: String, name: String, bookmark: Data?) throws -> Workspace {
        try transaction {
            if let clash = try workspaces().first(where: { Workspace.overlaps($0.path, path) }) {
                throw AssetStoreError.rejected("workspaceOverlap|\(clash.name)")
            }
            let id = UUID().uuidString
            let position = try count("SELECT COALESCE(MAX(position) + 1, 0) FROM workspace")
            try execute(
                "INSERT INTO workspace(id, name, path, bookmark, position) VALUES(?, ?, ?, ?, ?)",
                id, name, path, bookmark, position
            )
            return Workspace(id: id, name: name, path: path, bookmark: bookmark)
        }
    }

    func renameWorkspace(id: String, name: String) throws {
        try execute("UPDATE workspace SET name = ? WHERE id = ?", name, id)
    }

    func setWorkspaceBookmark(id: String, bookmark: Data) throws {
        try execute("UPDATE workspace SET bookmark = ? WHERE id = ?", bookmark, id)
    }

    /// Stores the outcome of a full scan, which later estimates and resumptions rely on.
    func recordFullScan(id: String, eventID: UInt64, deviceUUID: String?, itemCount: Int, seconds: Double) throws {
        try execute(
            "UPDATE workspace SET event_id = ?, device_uuid = ?, item_count = ?, scan_seconds = ? WHERE id = ?",
            Int64(bitPattern: eventID), deviceUUID, itemCount, seconds, id
        )
    }

    func recordEventID(id: String, eventID: UInt64) throws {
        try execute("UPDATE workspace SET event_id = ? WHERE id = ?", Int64(bitPattern: eventID), id)
    }

    /// Forgets the workspace. Files are not touched; assets that carry links or metadata stay so their
    /// contexts remain intact, everything else under the folder is dropped from the store.
    func removeWorkspace(id: String) throws {
        try transaction {
            guard let path = try workspaces().first(where: { $0.id == id })?.path else { return }
            let range = Self.pathRange(path)
            try execute("""
                DELETE FROM asset
                WHERE (path = ? OR (path >= ? AND path < ?))
                  AND id NOT IN (SELECT asset_id FROM asset_link)
                  AND id NOT IN (SELECT owner_id FROM metadata WHERE owner_type = 'asset')
                  AND id NOT IN (SELECT owner_id FROM feature_assignment WHERE owner_type = 'asset')
                """, path, range.lower, range.upper)
            try execute("DELETE FROM workspace WHERE id = ?", id)
        }
    }
}
