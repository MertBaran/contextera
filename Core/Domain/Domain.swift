import Foundation

enum NodeKind: String, Codable {
    case file
    case folder
    /// A directory macOS presents as a single item (`.app`, `.bundle`, document packages). Never descended into.
    case package
}

enum AppView: String, CaseIterable, Identifiable, Codable {
    case form = "Form"
    case tree = "Tree"
    case graph = "Graph"
    /// Kept in the model. The switcher hides it while Tree covers the same rows.
    case table = "Table"

    var id: String { rawValue }

    /// The views shown in the switcher, left to right.
    static let shown: [AppView] = [.form, .tree, .graph]

    var systemImage: String {
        switch self {
        case .tree: return "list.bullet.indent"
        case .table: return "tablecells"
        case .graph: return "circle.grid.2x2"
        case .form: return "rectangle.stack"
        }
    }
}

struct FileNode: Identifiable, Hashable, Sendable {
    let id: String
    let url: URL
    let kind: NodeKind
    let name: String
    let path: String
    let modifiedAt: Date?
    let sizeBytes: Int64?
    var isMissing: Bool = false
    var parentID: String?
    var createdAt: Date? = nil

    var fileExtension: String { kind == .folder ? "" : (name as NSString).pathExtension.lowercased() }
}

/// Immutable lookup structure over one workspace's nodes. Built off the main thread whenever nodes change,
/// so views never filter the full node list while rendering.
final class FileIndex: @unchecked Sendable {
    let rootID: String?
    let byID: [String: FileNode]
    private let childrenByParent: [String: [FileNode]]

    static let empty = FileIndex(nodes: [:], rootPath: nil)

    var count: Int { byID.count }
    var root: FileNode? { rootID.flatMap { byID[$0] } }

    init(nodes: [String: FileNode], rootPath: String?) {
        byID = nodes
        rootID = rootPath.flatMap { path in nodes.values.first { $0.path == path }?.id }

        var grouped: [String: [FileNode]] = [:]
        grouped.reserveCapacity(nodes.count / 4)
        for node in nodes.values {
            if let parent = node.parentID { grouped[parent, default: []].append(node) }
        }
        for key in grouped.keys {
            grouped[key]!.sort(by: Self.displayOrder)
        }
        childrenByParent = grouped
    }

    /// Folders first, then names in Finder order.
    static func displayOrder(_ a: FileNode, _ b: FileNode) -> Bool {
        let aFolder = a.kind == .folder, bFolder = b.kind == .folder
        if aFolder != bFolder { return aFolder }
        return a.name.localizedStandardCompare(b.name) == .orderedAscending
    }

    func children(of id: String) -> [FileNode] {
        childrenByParent[id] ?? []
    }

    /// Returns a new index with `changes` applied (inserted or replaced by id).
    func applying(_ changes: [FileNode], rootPath: String?) -> FileIndex {
        guard !changes.isEmpty else { return self }
        var nodes = byID
        for node in changes { nodes[node.id] = node }
        return FileIndex(nodes: nodes, rootPath: rootPath)
    }

    /// From the root down to `id`, both included. Cycles in stale data end the walk.
    func ancestry(of id: String?) -> [FileNode] {
        guard let root else { return [] }
        var chain: [FileNode] = []
        var seen: Set<String> = [root.id]
        var current = id.flatMap { byID[$0] }
        while let node = current, seen.insert(node.id).inserted {
            chain.insert(node, at: 0)
            current = node.parentID.flatMap { byID[$0] }
        }
        return [root] + chain
    }
}

/// A filesystem object as seen by a single scan, before it is matched to a stored asset.
struct ScannedItem: Hashable, Sendable {
    let url: URL
    let kind: NodeKind
    let name: String
    let path: String
    let parentPath: String?
    /// Volume UUID + file identifier. Survives renames and moves within a volume.
    let fileID: String?
    let modifiedAt: Date?
    let sizeBytes: Int64?
    var createdAt: Date? = nil
}

// MARK: - Workspaces

/// A folder Contextera indexes and watches. Several can exist side by side; they never overlap.
struct Workspace: Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    let path: String
    var bookmark: Data?
    /// Last FSEvents id whose changes are already in the store. Lets the next launch replay only what changed.
    var eventID: UInt64?
    /// FSEvents database of the volume the id belongs to; a different value means the id is meaningless.
    var deviceUUID: String?
    var itemCount: Int?
    var scanSeconds: Double?

    var url: URL { URL(fileURLWithPath: path, isDirectory: true) }

    static func overlaps(_ a: String, _ b: String) -> Bool {
        a == b || a.hasPrefix(b.hasSuffix("/") ? b : b + "/") || b.hasPrefix(a.hasSuffix("/") ? a : a + "/")
    }
}

/// Progress of a running full scan and the estimate shown to the user.
struct ScanStatus: Equatable, Sendable {
    var itemCount: Int
    var elapsed: TimeInterval
    /// 0...1, nil while there is nothing to base it on.
    var fraction: Double?
    var remaining: TimeInterval?

    /// `expected` comes from the previous scan of the same folder. Without it the share of finished folders
    /// is used, which underestimates early on, so no time is promised until a little work has been seen.
    static func estimate(itemCount: Int, elapsed: TimeInterval, expected: Int?, foldersDone: Int, foldersQueued: Int) -> ScanStatus {
        var fraction: Double?
        if let expected, expected > 0 {
            fraction = min(Double(itemCount) / Double(expected), 0.99)
        } else if foldersDone + foldersQueued > 0, foldersDone >= 20 {
            fraction = min(Double(foldersDone) / Double(foldersDone + foldersQueued), 0.99)
        }
        var remaining: TimeInterval?
        if let fraction, fraction >= 0.02, elapsed >= 0.5 {
            remaining = elapsed * (1 - fraction) / fraction
        }
        return ScanStatus(itemCount: itemCount, elapsed: elapsed, fraction: fraction, remaining: remaining)
    }
}

// MARK: - Language

enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case tr
    case en

    var id: String { rawValue }

    var endonym: String {
        switch self {
        case .tr: return "Türkçe"
        case .en: return "English"
        }
    }

    /// Preferred language identifiers. A copy, so it can run on any queue.
    /// `Locale.current` is not synchronized.
    static var preferred: [String] {
        (CFLocaleCopyPreferredLanguages() as? [String]) ?? []
    }

    /// The first supported language in the system list. An unsupported list stays English.
    static var system: AppLanguage { resolve(preferred) }

    static func resolve(_ preferred: [String]) -> AppLanguage {
        for identifier in preferred {
            if let language = AppLanguage(rawValue: code(of: identifier)) { return language }
        }
        return .en
    }

    /// Supported languages the system lists, apart from the interface language, in the system's order.
    static func definitionLanguages(preferred: [String], interface: AppLanguage) -> [AppLanguage] {
        var seen = Set<AppLanguage>()
        var result: [AppLanguage] = []
        for identifier in preferred {
            guard let language = AppLanguage(rawValue: code(of: identifier)),
                  language != interface,
                  seen.insert(language).inserted else { continue }
            result.append(language)
        }
        return result
    }

    /// The side written in this language, without copying the other side.
    func value(en: String, tr: String) -> String {
        self == .tr ? tr : en
    }

    func hasText(en: String, tr: String) -> Bool {
        !value(en: en, tr: tr).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func pick(en: String, tr: String) -> String {
        Bilingual(en: en, tr: tr).text(in: self)
    }

    private static func code(of identifier: String) -> String {
        let head = identifier.split(whereSeparator: { $0 == "-" || $0 == "_" }).first
        return head.map { String($0).lowercased() } ?? ""
    }
}

/// A user-defined name in both languages. An empty side copies the side that was filled in.
struct Bilingual: Hashable, Sendable {
    var en: String
    var tr: String

    func text(in language: AppLanguage) -> String {
        switch language {
        case .tr: return tr.isEmpty ? en : tr
        case .en: return en.isEmpty ? tr : en
        }
    }

    static func make(en: String, tr: String) -> Bilingual? {
        let en = en.trimmingCharacters(in: .whitespacesAndNewlines)
        let tr = tr.trimmingCharacters(in: .whitespacesAndNewlines)
        if en.isEmpty && tr.isEmpty { return nil }
        if en.isEmpty { return Bilingual(en: tr, tr: tr) }
        if tr.isEmpty { return Bilingual(en: en, tr: en) }
        return Bilingual(en: en, tr: tr)
    }
}

// MARK: - Contexts

/// User-manageable. Built-ins are seeded by the store and can be edited like any other.
struct ContextKind: Identifiable, Hashable, Sendable {
    let id: String
    /// English, or the only text when the user did not translate.
    var name: String
    var nameTR: String = ""
    var symbol: String
    /// `#RRGGBB`.
    var color: String = ContextKind.defaultColor
    /// Ordered; the first one is the initial status of new contexts.
    var statuses: [ContextStatus]

    static let defaultColor = "#8E8E93"
}

struct ContextStatus: Identifiable, Hashable, Sendable {
    let id: String
    let kindID: String
    var name: String
    var nameTR: String = ""
    /// Closed contexts let their `follow` assets fall into the archive.
    var isClosed: Bool
}

struct ContextItem: Identifiable, Hashable, Sendable {
    let id: String
    let kindID: String
    var kindName: String
    var kindNameTR: String = ""
    var symbol: String
    var title: String
    var status: ContextStatus
    let createdAt: Date
    /// The kind's color, `#RRGGBB`.
    var color: String = ContextKind.defaultColor
    /// A context may sit inside another context. Sets are a separate container.
    var parentID: String? = nil
    /// Empty means the kind symbol. A chosen image replaces the symbol.
    var iconSymbol: String = ""
    var iconImage: Data? = nil
}

/// A set: a name, a description, and whatever it contains. No kind, status, features, or metadata.
struct CollectionItem: Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var description: String
    var parentID: String?
    var iconSymbol: String = ""
    var iconImage: Data? = nil
}

/// Symbols offered when a set or a context has no picture of its own.
enum IconChoices {
    /// A stack, used when a set has no icon of its own.
    static let setSymbol = "square.stack.3d.up"
    static let symbols = [
        setSymbol, "folder", "book.closed", "lightbulb", "star", "flag",
        "tag", "person", "doc.text", "link", "archivebox", "heart", "globe", "pencil"
    ]
}

enum CollectionMemberKind: String, Sendable {
    case context
    case asset
}

/// One context or file placed in a set. Files here are the set's content, not a context link.
struct CollectionMember: Identifiable, Hashable, Sendable {
    var collectionID: String
    var kind: CollectionMemberKind
    var memberID: String
    var name: String
    var path: String
    var id: String { "\(collectionID)|\(kind.rawValue)|\(memberID)" }
}

/// A relation between two sets, direction preserved.
struct CollectionEdge: Identifiable, Hashable, Sendable {
    let id: String
    let sourceID: String
    let targetID: String
    let label: String
    var labelTR: String = ""
}

/// A relation between two files, seen from one of them.
struct AssetRelation: Identifiable, Hashable, Sendable {
    let id: String
    let type: RelationType
    let otherID: String
    let otherName: String
    let isOutgoing: Bool
    /// Optional text stored with the relation. Empty when the user left it blank.
    var note: String = ""

    var label: String { isOutgoing ? type.label : type.inverseLabel }
    var labelTR: String { isOutgoing ? type.labelTR : type.inverseLabelTR }
}

enum ArchiveBehavior: String, CaseIterable, Sendable {
    /// Archived when the context closes.
    case follow
    /// Stays active even when the context closes.
    case keep
}

struct Role: Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var nameTR: String = ""
    var archiveBehavior: ArchiveBehavior
}

/// An asset playing a role in a context.
struct AssetLink: Identifiable, Hashable, Sendable {
    let id: String
    let asset: FileNode
    let context: ContextItem
    let role: Role
}

struct RelationType: Identifiable, Hashable, Sendable {
    let id: String
    var label: String
    var labelTR: String = ""
    /// How the relation reads from the target's side.
    var inverseLabel: String
    var inverseLabelTR: String = ""
}

/// A relation seen from one context: `other` is the context on the far end.
struct ContextRelation: Identifiable, Hashable, Sendable {
    let id: String
    let type: RelationType
    let other: ContextItem
    let isOutgoing: Bool

    var label: String { isOutgoing ? type.label : type.inverseLabel }
    var labelTR: String { isOutgoing ? type.labelTR : type.inverseLabelTR }
}

/// A relation between two contexts, direction preserved. Used by the graph.
struct ContextEdge: Identifiable, Hashable, Sendable {
    let id: String
    let sourceID: String
    let targetID: String
    let label: String
    var labelTR: String = ""
}

enum MetadataOwner: String, Sendable {
    case asset, context
}

struct MetadataEntry: Identifiable, Hashable, Sendable {
    let key: String
    let value: String
    var id: String { key }
}

enum ArchiveState: Hashable, Sendable {
    case unlinked
    case active
    case archived

    /// An asset stays active while any of its links is to an open context or has a `keep` role.
    static func of(links: [(contextClosed: Bool, behavior: ArchiveBehavior)]) -> ArchiveState {
        guard !links.isEmpty else { return .unlinked }
        let keepsActive = links.contains { !$0.contextClosed || $0.behavior == .keep }
        return keepsActive ? .active : .archived
    }
}
