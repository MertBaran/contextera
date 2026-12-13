import AppKit
import SwiftUI

/// One folder's children as cards. The icon and name sit on the left; kind, size, date, contexts,
/// roles and state sit on the right, so a card can be read without opening it.
struct FormView<Menu: View>: View {
    @ObservedObject var model: AppModel
    @EnvironmentObject private var contextState: ContextsModel
    @EnvironmentObject private var features: FeatureCatalog
    let folderID: String?
    @Binding var selection: Set<String>
    let sortOrder: [KeyPathComparator<FileRow>]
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
        let rows = source.rows(under: folderID ?? model.index.rootID)
        ScrollView {
            LazyVGrid(columns: CardMetrics.columns, spacing: 10) {
                ForEach(rows) { row in
                    FormCard(row: row, language: model.language, isSelected: selection.contains(row.id))
                        .onTapGesture {
                            if NSApp.currentEvent?.clickCount == 2 { onPrimary([row.id]) } else { pick(row.id) }
                        }
                        .contextMenu { menu(selection.contains(row.id) ? selection : [row.id]) }
                }
            }
            .padding(4)
        }
    }

    private func pick(_ id: String) {
        if NSEvent.modifierFlags.contains(.command) {
            if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
        } else {
            selection = [id]
        }
    }
}

private struct FormCard: View {
    let row: FileRow
    let language: AppLanguage
    let isSelected: Bool
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            FileIcon(node: row.node, size: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(row.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                    .strikethrough(row.node.isMissing)
                    .foregroundStyle(row.node.isMissing ? .secondary : .primary)
                Text(facts)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .help(facts)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(width: CardMetrics.width, height: CardMetrics.height, alignment: .leading)
        .clipped()
        .background(fill, in: RoundedRectangle(cornerRadius: Theme.smallRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.smallRadius, style: .continuous)
                .strokeBorder(isSelected ? Theme.accent : Theme.hairline, lineWidth: isSelected ? 1.5 : 1)
        }
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
    }

    private var fill: Color {
        if isSelected { return Theme.accentSoft }
        if hovering { return Theme.raised }
        return Theme.surface
    }

    /// Facts that fit on two lines inside the fixed card. The rest is in the help tip.
    private var facts: String {
        var parts = [row.typeName]
        if let measure { parts.append(measure) }
        if let date = row.node.modifiedAt {
            parts.append(date.formatted(.dateTime.day().month(.abbreviated).year().hour().minute()))
        }
        if !row.contexts.isEmpty {
            parts.append(row.contexts.map(\.title).joined(separator: ", "))
        }
        if !row.roleNames.isEmpty { parts.append(row.roleNames) }
        if row.state == .active { parts.append(L10n.text(.active, language)) }
        if row.state == .archived { parts.append(L10n.text(.archived, language)) }
        if row.relationNames != "—" { parts.append(row.relationNames) }
        if row.featureNames != "—" { parts.append(row.featureNames) }
        if row.node.isMissing { parts.append(L10n.text(.missing, language)) }
        return parts.joined(separator: " · ")
    }

    private var measure: String? {
        if row.node.kind == .folder {
            if row.itemCount == 1 { return L10n.text(.oneItem, language) }
            return String(format: L10n.text(.itemsCount, language), row.itemCount.formatted())
        }
        guard let size = row.node.sizeBytes else { return nil }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}
