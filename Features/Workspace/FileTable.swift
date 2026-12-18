import AppIntents
import SwiftUI

/// Everything a row needs besides its node, shared by every row of one render. Lookups are dictionary
/// based, so cells never scan the full link list.
final class RowSource {
    let index: FileIndex
    let linksByAsset: [String: [AssetLink]]
    let archiveStates: [String: ArchiveState]
    let sortOrder: [KeyPathComparator<FileRow>]
    let language: AppLanguage
    let assetRelationLabels: [String: Bilingual]
    let featureLabels: [String: Bilingual]

    init(
        index: FileIndex, linksByAsset: [String: [AssetLink]], archiveStates: [String: ArchiveState],
        sortOrder: [KeyPathComparator<FileRow>], language: AppLanguage,
        assetRelationLabels: [String: Bilingual] = [:], featureLabels: [String: Bilingual] = [:]
    ) {
        self.index = index
        self.linksByAsset = linksByAsset
        self.archiveStates = archiveStates
        self.sortOrder = sortOrder
        self.language = language
        self.assetRelationLabels = assetRelationLabels
        self.featureLabels = featureLabels
    }

    /// Children of `parentID`, folders first, then by the table's sort order (or Finder order when unsorted).
    func rows(under parentID: String?) -> [FileRow] {
        guard let parentID else { return [] }
        let rows = index.children(of: parentID).map { FileRow(node: $0, source: self) }
        guard !sortOrder.isEmpty else { return rows }
        let folders = rows.filter { $0.node.kind == .folder }.sorted(using: sortOrder)
        let others = rows.filter { $0.node.kind != .folder }.sorted(using: sortOrder)
        return folders + others
    }
}

struct FileRow: Identifiable, Hashable {
    let node: FileNode
    let source: RowSource

    var id: String { node.id }

    /// Produced on demand, so only expanded folders cost anything.
    var children: [FileRow]? {
        node.kind == .folder ? source.rows(under: node.id) : nil
    }

    var name: String { node.name }
    var typeName: String { FileIcons.typeName(for: node, language: source.language) }
    var size: Int64 { node.kind == .folder ? -1 : node.sizeBytes ?? 0 }
    var itemCount: Int { node.kind == .folder ? source.index.children(of: node.id).count : 0 }
    var modified: Date { node.modifiedAt ?? .distantPast }
    var created: Date { node.createdAt ?? .distantPast }
    var fileExtension: String { node.fileExtension }
    var path: String { node.path }
    var links: [AssetLink] { source.linksByAsset[node.id] ?? [] }
    var contexts: [ContextItem] {
        var seen = Set<String>()
        return links.map(\.context).filter { seen.insert($0.id).inserted }
    }
    var contextCount: Int { contexts.count }
    var roleNames: String {
        var seen = Set<String>()
        return links.map { source.language.pick(en: $0.role.name, tr: $0.role.nameTR) }.filter { seen.insert($0).inserted }.joined(separator: ", ")
    }
    var state: ArchiveState { source.archiveStates[node.id] ?? .unlinked }
    var relationNames: String {
        let text = source.assetRelationLabels[node.id]?.text(in: source.language) ?? ""
        return text.isEmpty ? "—" : text
    }
    var featureNames: String {
        let text = source.featureLabels["asset|\(node.id)"]?.text(in: source.language) ?? ""
        return text.isEmpty ? "—" : text
    }
    var stateRank: Int {
        switch state {
        case .unlinked: return 0
        case .archived: return 1
        case .active: return 2
        }
    }

    // A new source means links or states changed, so rows from different renders never compare equal.
    static func == (a: FileRow, b: FileRow) -> Bool { a.node == b.node && a.source === b.source }
    func hash(into hasher: inout Hasher) { hasher.combine(node.id) }
}

/// The file table used by the Table and Tree views. Both share one column configuration.
struct FileTable<Menu: View>: View {
    enum Mode: Equatable {
        case folder(String?)
        case tree
    }

    @ObservedObject var model: AppModel
    @EnvironmentObject private var contextState: ContextsModel
    @EnvironmentObject private var features: FeatureCatalog
    let mode: Mode
    @Binding var selection: Set<String>
    @Binding var sortOrder: [KeyPathComparator<FileRow>]
    @Binding var columns: TableColumnCustomization<FileRow>
    @ViewBuilder let menu: (Set<String>) -> Menu
    let onPrimary: (Set<String>) -> Void

    var body: some View {
        let source = RowSource(
            index: model.index,
            linksByAsset: contextState.linksByAsset,
            archiveStates: contextState.archiveStates,
            sortOrder: sortOrder,
            language: model.language,
            assetRelationLabels: contextState.assetRelationLabels,
            featureLabels: features.labels
        )
        Group {
            switch mode {
            case .folder(let folderID):
                Table(source.rows(under: folderID ?? model.index.rootID), selection: $selection, sortOrder: $sortOrder, columnCustomization: $columns) {
                    fileColumns
                }
            case .tree:
                Table(source.rows(under: model.index.rootID), children: \.children, selection: $selection, sortOrder: $sortOrder, columnCustomization: $columns) {
                    fileColumns
                }
            }
        }
        .nativeSelectionAppearance(selection: selection)
        .appEntityIdentifier(forSelectionType: String.self) { id in
            EntityIdentifier(for: AssetEntity.self, identifier: id)
        }
        .contextMenu(forSelectionType: String.self, menu: menu, primaryAction: onPrimary)
        .scrollContentBackground(.hidden)
        .alternatingRowBackgrounds(.disabled)
    }

    @TableColumnBuilder<FileRow, KeyPathComparator<FileRow>>
    private var fileColumns: some TableColumnContent<FileRow, KeyPathComparator<FileRow>> {
        // Split so each builder call stays within its parameter limit.
        Group {
            TableColumn(model.t(.name), value: \FileRow.name) { NameCell(node: $0.node, language: model.language) }
                .width(min: 180, ideal: 300)
                .customizationID("name")
                .disabledCustomizationBehavior(.visibility)
            TableColumn(model.t(.fileKind), value: \FileRow.typeName) { Text($0.typeName).foregroundStyle(.secondary) }
                .width(min: 70, ideal: 130)
                .customizationID("kind")
            TableColumn(model.t(.contexts), value: \FileRow.contextCount) { ContextsCell(contexts: $0.contexts, language: model.language) }
                .width(min: 80, ideal: 200)
                .customizationID("contexts")
            TableColumn(model.t(.roles), value: \FileRow.roleNames) { Text($0.roleNames).foregroundStyle(.secondary) }
                .width(min: 60, ideal: 120)
                .customizationID("roles")
                .defaultVisibility(.hidden)
            TableColumn(model.t(.state), value: \FileRow.stateRank) { ArchiveStateLabel(state: $0.state, language: model.language) }
                .width(min: 60, ideal: 80)
                .customizationID("state")
        }
        Group {
            TableColumn(model.t(.size), value: \FileRow.size) { row in
                if row.node.kind != .folder, let size = row.node.sizeBytes {
                    Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)).monospacedDigit()
                } else {
                    Text("—").foregroundStyle(.tertiary)
                }
            }
            .width(min: 60, ideal: 80)
            .customizationID("size")
            TableColumn(model.t(.items), value: \FileRow.itemCount) { row in
                if row.node.kind == .folder {
                    Text(row.itemCount, format: .number).monospacedDigit()
                } else {
                    Text("—").foregroundStyle(.tertiary)
                }
            }
            .width(min: 50, ideal: 60)
            .customizationID("items")
            .defaultVisibility(.hidden)
            TableColumn(model.t(.modified), value: \FileRow.modified) { DateCell(date: $0.node.modifiedAt) }
                .width(min: 90, ideal: 130)
                .customizationID("modified")
            TableColumn(model.t(.created), value: \FileRow.created) { DateCell(date: $0.node.createdAt) }
                .width(min: 90, ideal: 130)
                .customizationID("created")
                .defaultVisibility(.hidden)
            TableColumn(model.t(.pathExtension), value: \FileRow.fileExtension) { Text($0.fileExtension).foregroundStyle(.secondary) }
                .width(min: 40, ideal: 60)
                .customizationID("extension")
                .defaultVisibility(.hidden)
            TableColumn(model.t(.path), value: \FileRow.path) { row in
                Text(row.path).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            .width(min: 120, ideal: 300)
            .customizationID("path")
            .defaultVisibility(.hidden)
            TableColumn(model.t(.relations), value: \FileRow.relationNames) { Text($0.relationNames).foregroundStyle(.secondary).lineLimit(1) }
                .width(min: 80, ideal: 180)
                .customizationID("relations")
                .defaultVisibility(.hidden)
            TableColumn(model.t(.features), value: \FileRow.featureNames) { Text($0.featureNames).foregroundStyle(.secondary).lineLimit(1) }
                .width(min: 80, ideal: 180)
                .customizationID("features")
                .defaultVisibility(.hidden)
        }
    }
}

struct NameCell: View {
    let node: FileNode
    var language: AppLanguage = .en

    var body: some View {
        HStack(spacing: 7) {
            FileIcon(node: node)
            Text(node.name)
                .lineLimit(1)
                .strikethrough(node.isMissing)
                .foregroundStyle(node.isMissing ? .secondary : .primary)
            if node.isMissing {
                Text(L10n.text(.missing, language))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.orange)
                    .help(L10n.text(.missingHelp, language))
            }
        }
    }
}

private struct ContextsCell: View {
    let contexts: [ContextItem]
    let language: AppLanguage

    var body: some View {
        if contexts.isEmpty {
            Text("—").foregroundStyle(.tertiary)
        } else {
            HStack(spacing: 4) {
                ForEach(contexts.prefix(2)) { ContextChip(context: $0, language: language) }
                if contexts.count > 2 {
                    Text("+\(contexts.count - 2)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help(contexts.dropFirst(2).map(\.title).joined(separator: "\n"))
                }
            }
        }
    }
}

private struct DateCell: View {
    let date: Date?

    var body: some View {
        if let date {
            Text(date, format: .dateTime.day().month(.abbreviated).year().hour().minute())
                .foregroundStyle(.secondary)
                .monospacedDigit()
        } else {
            Text("—").foregroundStyle(.tertiary)
        }
    }
}
