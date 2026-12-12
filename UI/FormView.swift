import AppKit
import SwiftUI

/// One folder's children as cards. The icon and name sit on the left; kind, size, date, contexts,
/// roles and state sit on the right, so a card can be read without opening it.
struct FormView<Menu: View>: View {
    @ObservedObject var model: AppModel
    let folderID: String?
    @Binding var selection: Set<String>
    let sortOrder: [KeyPathComparator<FileRow>]
    @ViewBuilder let menu: (Set<String>) -> Menu
    let onPrimary: (Set<String>) -> Void

    var body: some View {
        let source = RowSource(
            index: model.index,
            linksByAsset: model.linksByAsset,
            archiveStates: model.archiveStates,
            sortOrder: sortOrder,
            language: model.language
        )
        let rows = source.rows(under: folderID ?? model.index.rootID)
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 340), spacing: 10)], spacing: 10) {
                ForEach(rows) { row in
                    FormCard(row: row, language: model.language, isSelected: selection.contains(row.id))
                        .onTapGesture(count: 2) { onPrimary([row.id]) }
                        .onTapGesture { pick(row.id) }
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
        HStack(alignment: .center, spacing: 14) {
            FileIcon(node: row.node, size: 34)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(row.name)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                        .strikethrough(row.node.isMissing)
                        .foregroundStyle(row.node.isMissing ? .secondary : .primary)
                    if row.node.isMissing {
                        Text(L10n.text(.missing, language))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.orange)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .trailing, spacing: 4) {
                Text(row.typeName)
                    .font(.callout)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if let measure {
                        Text(measure)
                    }
                    if let date = row.node.modifiedAt {
                        if measure != nil {
                            Text("·").foregroundStyle(.tertiary)
                        }
                        Text(date, format: .dateTime.day().month(.abbreviated).year().hour().minute())
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                if !row.contexts.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(row.contexts.prefix(2)) { ContextChip(context: $0, language: language) }
                        if row.contexts.count > 2 {
                            Text("+\(row.contexts.count - 2)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .help(row.contexts.dropFirst(2).map(\.title).joined(separator: "\n"))
                        }
                    }
                }
                if !row.roleNames.isEmpty || row.state != .unlinked {
                    HStack(spacing: 8) {
                        if !row.roleNames.isEmpty {
                            Text(row.roleNames)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if row.state != .unlinked {
                            ArchiveStateLabel(state: row.state, language: language)
                                .font(.caption)
                        }
                    }
                }
            }
            .frame(maxWidth: 130, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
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

    private var measure: String? {
        if row.node.kind == .folder {
            if row.itemCount == 1 { return L10n.text(.oneItem, language) }
            return String(format: L10n.text(.itemsCount, language), row.itemCount.formatted())
        }
        guard let size = row.node.sizeBytes else { return nil }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}
