import Foundation
import SQLite3

enum AssetStoreError: Error, CustomStringConvertible {
    case sqlite(code: Int32, message: String)
    case rejected(String)

    var description: String {
        switch self {
        case let .sqlite(code, message): return "SQLite error \(code): \(message)"
        case let .rejected(reason): return reason
        }
    }
}

/// What a scan covered, so reconciling knows which stored rows it may mark missing.
enum ScanScope: Hashable, Sendable {
    /// The folder and everything below it.
    case subtree(String)
    /// The folder and its direct children.
    case folder(String)
}

/// Local store for everything Contextera knows that the filesystem does not.
/// The filesystem stays the source of truth for content, names and locations.
actor AssetStore {
    private let db: OpaquePointer

    /// `url == nil` opens an in-memory database.
    init(url: URL?) throws {
        var handle: OpaquePointer?
        let path = url?.path ?? ":memory:"
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &handle, flags, nil) == SQLITE_OK, let handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "cannot open \(path)"
            sqlite3_close(handle)
            throw AssetStoreError.sqlite(code: SQLITE_CANTOPEN, message: message)
        }
        db = handle
        try Self.configure(handle)
        try Self.migrate(handle)
    }

    deinit {
        sqlite3_close(db)
    }

    static func openDefault() throws -> AssetStore {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let dir = support.appendingPathComponent("Contextera", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return try AssetStore(url: dir.appendingPathComponent("contextera.sqlite"))
    }

    /// The schema generation stamped on this database. Existing rows are never rebuilt to raise it.
    func schemaVersion() throws -> Int {
        Int(try Self.userVersion(db))
    }

    // MARK: - Settings

    func data(forKey key: String) throws -> Data? {
        let stmt = try Self.prepare(db, "SELECT value FROM setting WHERE key = ?")
        defer { sqlite3_finalize(stmt) }
        Self.bind(stmt, 1, key)
        guard try Self.step(db, stmt) else { return nil }
        guard let bytes = sqlite3_column_blob(stmt, 0) else { return nil }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(stmt, 0)))
    }

    func setData(_ data: Data?, forKey key: String) throws {
        guard let data else {
            let stmt = try Self.prepare(db, "DELETE FROM setting WHERE key = ?")
            defer { sqlite3_finalize(stmt) }
            Self.bind(stmt, 1, key)
            _ = try Self.step(db, stmt)
            return
        }
        let stmt = try Self.prepare(db, "INSERT INTO setting(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value")
        defer { sqlite3_finalize(stmt) }
        Self.bind(stmt, 1, key)
        _ = data.withUnsafeBytes { sqlite3_bind_blob(stmt, 2, $0.baseAddress, Int32($0.count), Self.transient) }
        _ = try Self.step(db, stmt)
    }

    // MARK: - Assets

    /// Matches a scan against stored assets and returns every asset under `root`, including missing ones.
    ///
    /// Matching order: file identifier first, then path. The path fallback catches editors that save by
    /// replacing the file, which changes its identifier. Assets under `root` that the scan did not see are
    /// marked missing, never deleted.
    func reconcile(root: URL, items: [ScannedItem]) throws -> [FileNode] {
        _ = try reconcile(.subtree(root.path), items: items)
        return try assets(under: root)
    }

    /// Reconciles one scope and returns only the assets that changed (inserted, updated or now missing).
    ///
    /// `.subtree` expects a recursive scan of the folder; `.folder` expects the folder plus its direct children.
    /// Rows outside the scope are only touched when an item moved in from there. Unchanged rows are not written.
    func reconcile(_ scope: ScanScope, items: [ScannedItem]) throws -> [FileNode] {
        try transaction {
            try Self.exec(db, "PRAGMA defer_foreign_keys = ON")

            let scoped = try scopeRows(scope)
            var byFileID: [String: AssetRow] = [:]
            var byPath: [String: AssetRow] = [:]
            for row in scoped {
                if let fileID = row.fileID { byFileID[fileID] = row }
                // Prefer the present row when a missing one shares its path.
                if let other = byPath[row.path], !other.missing { continue }
                byPath[row.path] = row
            }

            // Hard links share an identifier; only the first path keeps it.
            var fileIDs: [String: String] = [:] // item path -> file id
            var seenFileIDs = Set<String>()
            for item in items {
                if let fileID = item.fileID, seenFileIDs.insert(fileID).inserted {
                    fileIDs[item.path] = fileID
                }
            }

            var matched: [String: AssetRow] = [:] // item path -> existing row
            var claimed = Set<String>()
            // Identifiers not held by any row; only these may be written to a row matched by path.
            var unheldFileIDs = Set<String>()
            for item in items {
                guard let fileID = fileIDs[item.path] else { continue }
                if let inScope = byFileID[fileID] {
                    matched[item.path] = inScope
                    claimed.insert(inScope.id)
                } else if let outside = try findRow(where: "file_id = ?", fileID) {
                    // Outside the scope the identifier means a move only if the old place is gone;
                    // otherwise it is another link to the same file and must not steal the row.
                    if outside.missing || !FileManager.default.fileExists(atPath: outside.path) {
                        matched[item.path] = outside
                        claimed.insert(outside.id)
                    } else {
                        fileIDs[item.path] = nil
                    }
                } else {
                    unheldFileIDs.insert(fileID)
                }
            }
            for item in items where matched[item.path] == nil {
                var candidate = byPath[item.path]
                if candidate == nil {
                    candidate = try findRow(where: "path = ? AND missing = 1", item.path)
                }
                guard let found = candidate, !claimed.contains(found.id) else { continue }
                // Editors that save by replacing the file change its identifier but not its path.
                if let fileID = fileIDs[item.path], !unheldFileIDs.contains(fileID) {
                    fileIDs[item.path] = nil
                }
                matched[item.path] = found
                claimed.insert(found.id)
            }

            var idByPath: [String: String] = [:]
            for item in items { idByPath[item.path] = matched[item.path]?.id ?? UUID().uuidString }
            func parentID(_ item: ScannedItem) throws -> String? {
                guard let parentPath = item.parentPath else { return nil }
                if let id = idByPath[parentPath] { return id }
                let id = try findRow(where: "path = ? ORDER BY missing LIMIT 1", parentPath)?.id
                idByPath[parentPath] = id
                return id
            }

            var changed: [FileNode] = []
            let upsert = try Self.prepare(db, """
                INSERT INTO asset(id, file_id, parent_id, kind, name, path, modified_at, size_bytes, created_at, missing)
                VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, 0)
                ON CONFLICT(id) DO UPDATE SET
                    file_id = excluded.file_id,
                    parent_id = excluded.parent_id,
                    kind = excluded.kind,
                    name = excluded.name,
                    path = excluded.path,
                    modified_at = excluded.modified_at,
                    size_bytes = excluded.size_bytes,
                    created_at = excluded.created_at,
                    missing = 0
                """)
            defer { sqlite3_finalize(upsert) }
            for item in items {
                let fresh = AssetRow(
                    id: idByPath[item.path]!,
                    fileID: fileIDs[item.path],
                    parentID: try parentID(item),
                    kind: item.kind,
                    name: item.name,
                    path: item.path,
                    modifiedAt: item.modifiedAt?.timeIntervalSince1970,
                    sizeBytes: item.sizeBytes,
                    createdAt: item.createdAt?.timeIntervalSince1970,
                    missing: false
                )
                if let existing = matched[item.path], existing == fresh { continue }

                sqlite3_reset(upsert)
                Self.bind(upsert, 1, fresh.id)
                Self.bind(upsert, 2, fresh.fileID)
                Self.bind(upsert, 3, fresh.parentID)
                Self.bind(upsert, 4, fresh.kind.rawValue)
                Self.bind(upsert, 5, fresh.name)
                Self.bind(upsert, 6, fresh.path)
                Self.bind(upsert, 7, fresh.modifiedAt)
                Self.bind(upsert, 8, fresh.sizeBytes)
                Self.bind(upsert, 9, fresh.createdAt)
                _ = try Self.step(db, upsert)
                changed.append(fresh.node)
            }

            // Whatever the scope held that the scan did not see is missing. A missing folder takes its
            // subtree with it, which a folder-scoped scan cannot see on its own.
            var gone = scoped.filter { !claimed.contains($0.id) && !$0.missing }
            if case .folder = scope {
                for folder in gone where folder.kind == .folder {
                    let range = Self.pathRange(folder.path)
                    gone += try rows(where: "missing = 0 AND path >= ? AND path < ?", range.lower, range.upper)
                }
            }
            let markMissing = try Self.prepare(db, "UPDATE asset SET missing = 1 WHERE id = ? AND missing = 0")
            defer { sqlite3_finalize(markMissing) }
            var marked = Set<String>()
            for var row in gone where !claimed.contains(row.id) && marked.insert(row.id).inserted {
                sqlite3_reset(markMissing)
                Self.bind(markMissing, 1, row.id)
                _ = try Self.step(db, markMissing)
                row.missing = true
                changed.append(row.node)
            }
            return changed
        }
    }

    func assets(under root: URL) throws -> [FileNode] {
        let range = Self.pathRange(root.path)
        return try query(
            "SELECT \(Self.assetColumns) FROM asset a WHERE a.path = ? OR (a.path >= ? AND a.path < ?)",
            root.path, range.lower, range.upper
        ) { Self.assetNode($0, from: 0) }
    }

    func asset(id: String) throws -> FileNode? {
        try query("SELECT \(Self.assetColumns) FROM asset a WHERE a.id = ?", id) { Self.assetNode($0, from: 0) }.first
    }

    /// Files and folders already indexed under the given workspace roots, or the members of one set or context.
    /// An empty name with no set and no context returns nothing, so the whole index is never listed.
    func searchAssets(name raw: String, roots: [String], collectionID: String?, contextID: String?, excluding: String?, limit: Int = 40) throws -> [FileNode] {
        let queryText = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if queryText.isEmpty, collectionID == nil, contextID == nil { return [] }
        var sql = "SELECT DISTINCT \(Self.assetColumns) FROM asset a "
        var args: [Any?] = []
        if let collectionID {
            sql += "JOIN collection_member m ON m.member_id = a.id AND m.member_type = 'asset' AND m.collection_id = ? "
            args.append(collectionID)
        }
        if let contextID {
            sql += "JOIN asset_link l ON l.asset_id = a.id AND l.context_id = ? "
            args.append(contextID)
        }
        var clauses = ["a.missing = 0"]
        if let excluding {
            clauses.append("a.id != ?")
            args.append(excluding)
        }
        if !queryText.isEmpty {
            clauses.append("a.name LIKE ? ESCAPE '\\'")
            args.append(Self.likeContains(queryText))
        }
        if collectionID == nil, contextID == nil {
            guard !roots.isEmpty else { return [] }
            let paths = roots.map { _ in "(a.path = ? OR a.path LIKE ? ESCAPE '\\')" }.joined(separator: " OR ")
            clauses.append("(\(paths))")
            for root in roots {
                args.append(root)
                let prefix = root.hasSuffix("/") ? root : root + "/"
                args.append(Self.likePrefix(prefix))
            }
        }
        sql += "WHERE " + clauses.joined(separator: " AND ") + " ORDER BY a.name LIMIT ?"
        args.append(limit)
        return try query(sql, arguments: args) { Self.assetNode($0, from: 0) }
    }

    /// Columns: id, kind, name, path, modified_at, size_bytes, missing, parent_id, created_at — starting at `from`.
    static let assetColumns = "a.id, a.kind, a.name, a.path, a.modified_at, a.size_bytes, a.missing, a.parent_id, a.created_at"
    static let assetColumnCount: Int32 = 9

    static func assetNode(_ stmt: OpaquePointer, from i: Int32) -> FileNode {
        let path = text(stmt, i + 3) ?? ""
        let kind = NodeKind(rawValue: text(stmt, i + 1) ?? "") ?? .file
        return FileNode(
            id: text(stmt, i) ?? "",
            url: URL(fileURLWithPath: path, isDirectory: kind != .file),
            kind: kind,
            name: text(stmt, i + 2) ?? "",
            path: path,
            modifiedAt: double(stmt, i + 4).map { Date(timeIntervalSince1970: $0) },
            sizeBytes: sqlite3_column_type(stmt, i + 5) == SQLITE_NULL ? nil : sqlite3_column_int64(stmt, i + 5),
            isMissing: sqlite3_column_int(stmt, i + 6) != 0,
            parentID: text(stmt, i + 7),
            createdAt: double(stmt, i + 8).map { Date(timeIntervalSince1970: $0) }
        )
    }

    /// Everything strictly below `path`, as an index-friendly half-open range: `/a/` ..< `/a0`.
    static func pathRange(_ path: String) -> (lower: String, upper: String) {
        let lower = prefix(path)
        return (lower, String(lower.dropLast()) + "0")
    }

    // MARK: - Private

    /// An asset row exactly as stored, used to skip writes that would change nothing.
    private struct AssetRow: Equatable {
        let id: String
        var fileID: String?
        var parentID: String?
        var kind: NodeKind
        var name: String
        var path: String
        var modifiedAt: Double?
        var sizeBytes: Int64?
        var createdAt: Double?
        var missing: Bool

        var node: FileNode {
            FileNode(
                id: id,
                url: URL(fileURLWithPath: path, isDirectory: kind != .file),
                kind: kind,
                name: name,
                path: path,
                modifiedAt: modifiedAt.map { Date(timeIntervalSince1970: $0) },
                sizeBytes: sizeBytes,
                isMissing: missing,
                parentID: parentID,
                createdAt: createdAt.map { Date(timeIntervalSince1970: $0) }
            )
        }
    }

    private static let rowColumns = "id, file_id, parent_id, kind, name, path, modified_at, size_bytes, created_at, missing"

    private static func assetRow(_ stmt: OpaquePointer) -> AssetRow {
        AssetRow(
            id: text(stmt, 0) ?? "",
            fileID: text(stmt, 1),
            parentID: text(stmt, 2),
            kind: NodeKind(rawValue: text(stmt, 3) ?? "") ?? .file,
            name: text(stmt, 4) ?? "",
            path: text(stmt, 5) ?? "",
            modifiedAt: double(stmt, 6),
            sizeBytes: sqlite3_column_type(stmt, 7) == SQLITE_NULL ? nil : sqlite3_column_int64(stmt, 7),
            createdAt: double(stmt, 8),
            missing: sqlite3_column_int(stmt, 9) != 0
        )
    }

    private func rows(where condition: String, _ args: Any?...) throws -> [AssetRow] {
        let stmt = try Self.prepare(db, "SELECT \(Self.rowColumns) FROM asset WHERE \(condition)")
        defer { sqlite3_finalize(stmt) }
        Self.bindAll(stmt, args)
        var rows: [AssetRow] = []
        while try Self.step(db, stmt) {
            rows.append(Self.assetRow(stmt))
        }
        return rows
    }

    private func findRow(where condition: String, _ arg: String) throws -> AssetRow? {
        try rows(where: condition, arg).first
    }

    private func scopeRows(_ scope: ScanScope) throws -> [AssetRow] {
        switch scope {
        case .subtree(let path):
            let range = Self.pathRange(path)
            return try rows(where: "path = ? OR (path >= ? AND path < ?)", path, range.lower, range.upper)
        case .folder(let path):
            return try rows(where: "path = ? OR parent_id IN (SELECT id FROM asset WHERE path = ?)", path, path)
        }
    }

    /// Applied on every connection. WAL and foreign keys stay on; a busy writer waits instead of failing the UI.
    private static func configure(_ db: OpaquePointer) throws {
        try exec(db, "PRAGMA foreign_keys = ON")
        try exec(db, "PRAGMA journal_mode = WAL")
        try exec(db, "PRAGMA busy_timeout = 5000")
    }

    /// Current generation. Files written by the earlier 1…7 ladder are this same schema.
    /// A higher number belongs to a newer app and is left unopened. Rows are never rebuilt.
    private static let schemaVersion: Int32 = 7

    private static func migrate(_ db: OpaquePointer) throws {
        let version = try userVersion(db)
        if version > schemaVersion {
            throw AssetStoreError.sqlite(code: SQLITE_ERROR, message: "schema version \(version) is newer than this app")
        }
        if version < schemaVersion {
            try migration1(db)
            try setUserVersion(db, schemaVersion)
        }
    }

    /// The current schema for an empty database, and any missing table or column for one that already has rows.
    private static func migration1(_ db: OpaquePointer) throws {
        if !tableExists(db, "asset") {
            try exec(db, currentSchema)
            return
        }
        try exec(db, supplementalTables)
        try addColumn(db, "asset", "created_at", "created_at REAL")
        try addColumn(db, "context_kind", "color", "color TEXT")
        try addColumn(db, "context_kind", "name_tr", "name_tr TEXT NOT NULL DEFAULT ''")
        try addColumn(db, "context_status", "name_tr", "name_tr TEXT NOT NULL DEFAULT ''")
        try addColumn(db, "role", "name_tr", "name_tr TEXT NOT NULL DEFAULT ''")
        try addColumn(db, "relation_type", "label_tr", "label_tr TEXT NOT NULL DEFAULT ''")
        try addColumn(db, "relation_type", "inverse_tr", "inverse_tr TEXT NOT NULL DEFAULT ''")
        try addColumn(db, "context", "parent_id", "parent_id TEXT")
        try addColumn(db, "context", "icon_symbol", "icon_symbol TEXT NOT NULL DEFAULT ''")
        try addColumn(db, "context", "icon_image", "icon_image BLOB")
        try addColumn(db, "collection", "icon_symbol", "icon_symbol TEXT NOT NULL DEFAULT ''")
        try addColumn(db, "collection", "icon_image", "icon_image BLOB")
        try addColumn(db, "asset_relation", "note", "note TEXT NOT NULL DEFAULT ''")
        try addColumn(db, "feature_assignment", "includes_contents", "includes_contents INTEGER NOT NULL DEFAULT 0")
        try exec(db, "CREATE INDEX IF NOT EXISTS context_parent ON context(parent_id)")
        try exec(db, builtinSeed)
    }

    private static func userVersion(_ db: OpaquePointer) throws -> Int32 {
        let stmt = try prepare(db, "PRAGMA user_version")
        defer { sqlite3_finalize(stmt) }
        guard try step(db, stmt) else { return 0 }
        return sqlite3_column_int(stmt, 0)
    }

    private static func setUserVersion(_ db: OpaquePointer, _ version: Int32) throws {
        try exec(db, "PRAGMA user_version = \(version)")
    }

    private static func tableExists(_ db: OpaquePointer, _ name: String) -> Bool {
        guard let stmt = try? prepare(db, "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?") else { return false }
        defer { sqlite3_finalize(stmt) }
        bind(stmt, 1, name)
        return (try? step(db, stmt)) == true
    }

    private static func columnExists(_ db: OpaquePointer, _ table: String, _ column: String) -> Bool {
        guard let stmt = try? prepare(db, "PRAGMA table_info(\(table))") else { return false }
        defer { sqlite3_finalize(stmt) }
        while (try? step(db, stmt)) == true {
            if text(stmt, 1) == column { return true }
        }
        return false
    }

    private static func addColumn(_ db: OpaquePointer, _ table: String, _ column: String, _ definition: String) throws {
        guard tableExists(db, table), !columnExists(db, table, column) else { return }
        try exec(db, "ALTER TABLE \(table) ADD COLUMN \(definition)")
    }

    private static let supplementalTables = """
        CREATE TABLE IF NOT EXISTS workspace(
            id TEXT PRIMARY KEY, name TEXT NOT NULL, path TEXT NOT NULL UNIQUE, bookmark BLOB,
            position INTEGER NOT NULL, event_id INTEGER, device_uuid TEXT, item_count INTEGER, scan_seconds REAL
        );
        CREATE TABLE IF NOT EXISTS collection(
            id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT NOT NULL DEFAULT '',
            parent_id TEXT REFERENCES collection(id) ON DELETE SET NULL, position INTEGER NOT NULL,
            icon_symbol TEXT NOT NULL DEFAULT '', icon_image BLOB
        );
        CREATE INDEX IF NOT EXISTS collection_parent ON collection(parent_id);
        CREATE TABLE IF NOT EXISTS collection_member(
            collection_id TEXT NOT NULL REFERENCES collection(id) ON DELETE CASCADE,
            member_type TEXT NOT NULL CHECK(member_type IN ('context', 'asset')),
            member_id TEXT NOT NULL, position INTEGER NOT NULL,
            PRIMARY KEY(collection_id, member_type, member_id)
        );
        CREATE TABLE IF NOT EXISTS collection_link(
            id TEXT PRIMARY KEY,
            source_id TEXT NOT NULL REFERENCES collection(id) ON DELETE CASCADE,
            target_id TEXT NOT NULL REFERENCES collection(id) ON DELETE CASCADE,
            type TEXT NOT NULL, created_at REAL NOT NULL,
            UNIQUE(source_id, target_id, type)
        );
        CREATE TABLE IF NOT EXISTS asset_relation(
            id TEXT PRIMARY KEY,
            source_id TEXT NOT NULL REFERENCES asset(id) ON DELETE CASCADE,
            target_id TEXT NOT NULL REFERENCES asset(id) ON DELETE CASCADE,
            type TEXT NOT NULL, created_at REAL NOT NULL, note TEXT NOT NULL DEFAULT '',
            UNIQUE(source_id, target_id, type)
        );
        CREATE INDEX IF NOT EXISTS asset_relation_target ON asset_relation(target_id);
        CREATE TABLE IF NOT EXISTS feature_template(
            id TEXT PRIMARY KEY, name TEXT NOT NULL, name_tr TEXT NOT NULL DEFAULT '', position INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS feature_field(
            id TEXT PRIMARY KEY, template_id TEXT NOT NULL REFERENCES feature_template(id) ON DELETE CASCADE,
            type TEXT NOT NULL, title TEXT NOT NULL, title_tr TEXT NOT NULL DEFAULT '',
            required INTEGER NOT NULL DEFAULT 0, list_multiple INTEGER NOT NULL DEFAULT 0,
            default_text TEXT NOT NULL DEFAULT '', position INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS feature_column(
            id TEXT PRIMARY KEY, field_id TEXT NOT NULL REFERENCES feature_field(id) ON DELETE CASCADE,
            type TEXT NOT NULL, title TEXT NOT NULL, title_tr TEXT NOT NULL DEFAULT '',
            list_multiple INTEGER NOT NULL DEFAULT 0, position INTEGER NOT NULL
        );
        CREATE TABLE IF NOT EXISTS feature_option(
            id TEXT PRIMARY KEY,
            field_id TEXT REFERENCES feature_field(id) ON DELETE CASCADE,
            column_id TEXT REFERENCES feature_column(id) ON DELETE CASCADE,
            label TEXT NOT NULL, label_tr TEXT NOT NULL DEFAULT '', position INTEGER NOT NULL,
            CHECK ((field_id IS NULL) <> (column_id IS NULL))
        );
        CREATE TABLE IF NOT EXISTS feature_assignment(
            owner_type TEXT NOT NULL, owner_id TEXT NOT NULL,
            template_id TEXT NOT NULL REFERENCES feature_template(id) ON DELETE RESTRICT,
            includes_contents INTEGER NOT NULL DEFAULT 0,
            PRIMARY KEY(owner_type, owner_id, template_id)
        );
        CREATE TABLE IF NOT EXISTS feature_value(
            owner_type TEXT NOT NULL, owner_id TEXT NOT NULL,
            field_id TEXT NOT NULL REFERENCES feature_field(id) ON DELETE CASCADE,
            text_value TEXT NOT NULL DEFAULT '',
            PRIMARY KEY(owner_type, owner_id, field_id)
        );
        CREATE INDEX IF NOT EXISTS feature_assignment_template ON feature_assignment(template_id);
        CREATE INDEX IF NOT EXISTS feature_value_field ON feature_value(field_id);
        """

    private static let builtinSeed = """
        INSERT OR IGNORE INTO role(id, name, name_tr, archive_behavior, built_in) VALUES
            ('role.source', 'Source', 'Kaynak', 'follow', 1),
            ('role.draft', 'Draft', 'Taslak', 'follow', 1),
            ('role.reference', 'Reference', 'Referans', 'follow', 1),
            ('role.output', 'Output', 'Çıktı', 'keep', 1),
            ('role.evidence', 'Evidence', 'Kanıt', 'keep', 1);
        INSERT OR IGNORE INTO context_kind(id, name, name_tr, symbol, position, color) VALUES
            ('kind.problem', 'Problem', 'Sorun', 'exclamationmark.triangle', 0, '#E5735A'),
            ('kind.need', 'Need', 'İhtiyaç', 'target', 1, '#E0A43C'),
            ('kind.question', 'Question', 'Soru', 'questionmark.circle', 2, '#4FA3E0'),
            ('kind.concept', 'Concept', 'Kavram', 'lightbulb', 3, '#9A7BEA'),
            ('kind.thesis', 'Thesis', 'Tez', 'text.quote', 4, '#4DB38A');
        INSERT OR IGNORE INTO context_status(id, kind_id, name, name_tr, closed, position) VALUES
            ('status.problem.open', 'kind.problem', 'Open', 'Açık', 0, 0),
            ('status.problem.onHold', 'kind.problem', 'On hold', 'Beklemede', 0, 1),
            ('status.problem.resolved', 'kind.problem', 'Resolved', 'Çözüldü', 1, 2),
            ('status.problem.archived', 'kind.problem', 'Archived', 'Arşivlendi', 1, 3),
            ('status.need.active', 'kind.need', 'Active', 'Aktif', 0, 0),
            ('status.need.inactive', 'kind.need', 'Inactive', 'Pasif', 1, 1),
            ('status.need.archived', 'kind.need', 'Archived', 'Arşivlendi', 1, 2),
            ('status.question.open', 'kind.question', 'Open', 'Açık', 0, 0),
            ('status.question.answered', 'kind.question', 'Answered', 'Yanıtlandı', 1, 1),
            ('status.question.archived', 'kind.question', 'Archived', 'Arşivlendi', 1, 2),
            ('status.concept.active', 'kind.concept', 'Active', 'Aktif', 0, 0),
            ('status.concept.archived', 'kind.concept', 'Archived', 'Arşivlendi', 1, 1),
            ('status.thesis.active', 'kind.thesis', 'Active', 'Aktif', 0, 0),
            ('status.thesis.archived', 'kind.thesis', 'Archived', 'Arşivlendi', 1, 1);
        INSERT OR IGNORE INTO relation_type(id, label, label_tr, inverse_label, inverse_tr) VALUES
            ('rel.arisesFrom', 'arises from', 'kaynaklanır', 'gives rise to', 'yol açar'),
            ('rel.partOf', 'is part of', 'parçasıdır', 'contains', 'kapsar'),
            ('rel.supersedes', 'supersedes', 'yerine geçer', 'is superseded by', 'yerini bırakır'),
            ('rel.supports', 'supports', 'destekler', 'is supported by', 'desteklenir'),
            ('rel.objectsTo', 'objects to', 'itiraz eder', 'is objected to by', 'itiraz edilir'),
            ('rel.presupposes', 'presupposes', 'varsayar', 'is presupposed by', 'varsayılır'),
            ('rel.relatedTo', 'is related to', 'ilişkilidir', 'is related to', 'ilişkilidir');
        """

    private static let currentSchema = """
        BEGIN;
        CREATE TABLE asset(
            id TEXT PRIMARY KEY, file_id TEXT UNIQUE,
            parent_id TEXT REFERENCES asset(id) ON DELETE SET NULL,
            kind TEXT NOT NULL, name TEXT NOT NULL, path TEXT NOT NULL,
            modified_at REAL, size_bytes INTEGER, missing INTEGER NOT NULL DEFAULT 0, created_at REAL
        );
        CREATE INDEX asset_path ON asset(path);
        CREATE INDEX asset_parent ON asset(parent_id);
        CREATE TABLE setting(key TEXT PRIMARY KEY, value BLOB);
        CREATE TABLE context_kind(
            id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE COLLATE NOCASE, name_tr TEXT NOT NULL DEFAULT '',
            symbol TEXT NOT NULL, position INTEGER NOT NULL, color TEXT
        );
        CREATE TABLE context_status(
            id TEXT PRIMARY KEY, kind_id TEXT NOT NULL REFERENCES context_kind(id) ON DELETE CASCADE,
            name TEXT NOT NULL COLLATE NOCASE, name_tr TEXT NOT NULL DEFAULT '',
            closed INTEGER NOT NULL, position INTEGER NOT NULL, UNIQUE(kind_id, name)
        );
        CREATE TABLE context(
            id TEXT PRIMARY KEY, kind TEXT NOT NULL, title TEXT NOT NULL, status TEXT NOT NULL,
            created_at REAL NOT NULL, parent_id TEXT REFERENCES context(id) ON DELETE SET NULL,
            icon_symbol TEXT NOT NULL DEFAULT '', icon_image BLOB
        );
        CREATE INDEX context_parent ON context(parent_id);
        CREATE INDEX context_kind_idx ON context(kind);
        CREATE INDEX context_status_idx ON context(status);
        CREATE TABLE role(
            id TEXT PRIMARY KEY, name TEXT NOT NULL UNIQUE COLLATE NOCASE, name_tr TEXT NOT NULL DEFAULT '',
            archive_behavior TEXT NOT NULL, built_in INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE relation_type(
            id TEXT PRIMARY KEY, label TEXT NOT NULL UNIQUE COLLATE NOCASE, label_tr TEXT NOT NULL DEFAULT '',
            inverse_label TEXT NOT NULL, inverse_tr TEXT NOT NULL DEFAULT ''
        );
        CREATE TABLE asset_link(
            id TEXT PRIMARY KEY, asset_id TEXT NOT NULL REFERENCES asset(id) ON DELETE CASCADE,
            context_id TEXT NOT NULL REFERENCES context(id) ON DELETE CASCADE,
            role_id TEXT NOT NULL REFERENCES role(id), note TEXT, created_at REAL NOT NULL,
            UNIQUE(asset_id, context_id, role_id)
        );
        CREATE INDEX asset_link_context ON asset_link(context_id);
        CREATE TABLE context_link(
            id TEXT PRIMARY KEY, source_id TEXT NOT NULL REFERENCES context(id) ON DELETE CASCADE,
            target_id TEXT NOT NULL REFERENCES context(id) ON DELETE CASCADE,
            type TEXT NOT NULL, note TEXT, created_at REAL NOT NULL,
            UNIQUE(source_id, target_id, type)
        );
        CREATE INDEX context_link_target ON context_link(target_id);
        CREATE TABLE metadata(
            owner_type TEXT NOT NULL, owner_id TEXT NOT NULL, key TEXT NOT NULL, value TEXT NOT NULL,
            PRIMARY KEY(owner_type, owner_id, key)
        );
        CREATE TABLE workspace(
            id TEXT PRIMARY KEY, name TEXT NOT NULL, path TEXT NOT NULL UNIQUE, bookmark BLOB,
            position INTEGER NOT NULL, event_id INTEGER, device_uuid TEXT, item_count INTEGER, scan_seconds REAL
        );
        \(supplementalTables)
        \(builtinSeed)
        COMMIT;
        """

    // MARK: - Statement helpers

    /// Supported argument types: String, Int, Int64, Double, Bool, Data, nil.
    func execute(_ sql: String, _ args: Any?...) throws {
        let stmt = try Self.prepare(db, sql)
        defer { sqlite3_finalize(stmt) }
        Self.bindAll(stmt, args)
        _ = try Self.step(db, stmt)
    }

    func query<T>(_ sql: String, _ args: Any?..., row: (OpaquePointer) -> T) throws -> [T] {
        try query(sql, arguments: args, row: row)
    }

    func query<T>(_ sql: String, arguments: [Any?], row: (OpaquePointer) -> T) throws -> [T] {
        let stmt = try Self.prepare(db, sql)
        defer { sqlite3_finalize(stmt) }
        Self.bindAll(stmt, arguments)
        var rows: [T] = []
        while try Self.step(db, stmt) {
            rows.append(row(stmt))
        }
        return rows
    }

    private static func likeContains(_ raw: String) -> String {
        "%\(likeEscaped(raw))%"
    }

    private static func likePrefix(_ raw: String) -> String {
        "\(likeEscaped(raw))%"
    }

    private static func likeEscaped(_ raw: String) -> String {
        var out = ""
        for character in raw {
            if character == "\\" || character == "%" || character == "_" { out.append("\\") }
            out.append(character)
        }
        return out
    }

    func transaction<T>(_ body: () throws -> T) throws -> T {
        try Self.exec(db, "BEGIN IMMEDIATE")
        do {
            let result = try body()
            try Self.exec(db, "COMMIT")
            return result
        } catch {
            try? Self.exec(db, "ROLLBACK")
            throw error
        }
    }

    private static func bindAll(_ stmt: OpaquePointer, _ args: [Any?]) {
        for (offset, arg) in args.enumerated() {
            let index = Int32(offset + 1)
            switch arg {
            case let value as String: bind(stmt, index, value)
            case let value as Int: bind(stmt, index, Int64(value))
            case let value as Int64: bind(stmt, index, value)
            case let value as Double: bind(stmt, index, value)
            case let value as Bool: bind(stmt, index, Int64(value ? 1 : 0))
            case let value as Data:
                _ = value.withUnsafeBytes { sqlite3_bind_blob(stmt, index, $0.baseAddress, Int32($0.count), transient) }
            default: sqlite3_bind_null(stmt, index)
            }
        }
    }

    private static func prefix(_ rootPath: String) -> String {
        rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
    }

    // MARK: - SQLite helpers

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private static func exec(_ db: OpaquePointer, _ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw error(db) }
    }

    private static func prepare(_ db: OpaquePointer, _ sql: String) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { throw error(db) }
        return stmt
    }

    /// Returns true while rows are available.
    private static func step(_ db: OpaquePointer, _ stmt: OpaquePointer) throws -> Bool {
        switch sqlite3_step(stmt) {
        case SQLITE_ROW: return true
        case SQLITE_DONE: return false
        default: throw error(db)
        }
    }

    private static func error(_ db: OpaquePointer) -> AssetStoreError {
        .sqlite(code: sqlite3_errcode(db), message: String(cString: sqlite3_errmsg(db)))
    }

    private static func bind(_ stmt: OpaquePointer, _ index: Int32, _ value: String?) {
        if let value { sqlite3_bind_text(stmt, index, value, -1, transient) } else { sqlite3_bind_null(stmt, index) }
    }

    private static func bind(_ stmt: OpaquePointer, _ index: Int32, _ value: Int64?) {
        if let value { sqlite3_bind_int64(stmt, index, value) } else { sqlite3_bind_null(stmt, index) }
    }

    private static func bind(_ stmt: OpaquePointer, _ index: Int32, _ value: Double?) {
        if let value { sqlite3_bind_double(stmt, index, value) } else { sqlite3_bind_null(stmt, index) }
    }

    static func text(_ stmt: OpaquePointer, _ index: Int32) -> String? {
        sqlite3_column_text(stmt, index).map { String(cString: $0) }
    }

    static func double(_ stmt: OpaquePointer, _ index: Int32) -> Double? {
        sqlite3_column_type(stmt, index) == SQLITE_NULL ? nil : sqlite3_column_double(stmt, index)
    }

    static func blob(_ stmt: OpaquePointer, _ index: Int32) -> Data? {
        guard let bytes = sqlite3_column_blob(stmt, index) else { return nil }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(stmt, index)))
    }

    static func optionalInt(_ stmt: OpaquePointer, _ index: Int32) -> Int64? {
        sqlite3_column_type(stmt, index) == SQLITE_NULL ? nil : sqlite3_column_int64(stmt, index)
    }

    static func int(_ stmt: OpaquePointer, _ index: Int32) -> Int {
        Int(sqlite3_column_int64(stmt, index))
    }

    func count(_ sql: String, _ args: Any?...) throws -> Int {
        let stmt = try Self.prepare(db, sql)
        defer { sqlite3_finalize(stmt) }
        Self.bindAll(stmt, args)
        return try Self.step(db, stmt) ? Self.int(stmt, 0) : 0
    }
}
