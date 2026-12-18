import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Browser

/// Form, Tree and Graph for one set or one context. Its children are the rows, the way a folder's children are.
struct StructureBrowser: View {
    @ObservedObject var model: AppModel
    @EnvironmentObject private var contextState: ContextsModel
    @EnvironmentObject private var collectionState: CollectionsModel
    @EnvironmentObject private var features: FeatureCatalog
    let selection: SidebarSelection
    let onOpenFile: (FileNode) -> Void

    @State private var picked = Set<String>()
    @State private var adding: [String]?
    @State private var relating: RowTarget?
    @State private var childContext = false
    @State private var showingInfo = false
    @State private var deletingSet: CollectionItem?
    @State private var deletingContext: ContextItem?
    @SceneStorage("structureColumns") private var structureColumns = TableColumnCustomization<StructureRow>()

    private var entries: [BrowseEntry] {
        model.entries(
            in: selection,
            contexts: contextState.contexts,
            links: contextState.allLinks,
            collections: collectionState.collections,
            members: collectionState.members
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            switch model.currentView {
            case .form:
                form
            case .tree:
                tree
            case .graph:
                GraphView(
                    model: model,
                    place: entries,
                    detailFollowsSelection: false,
                    detailOpen: false,
                    onInspect: { showingInfo = true },
                    onSelect: { if let id = $0 { picked = [id] } },
                    onOpenAsset: onOpenFile
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .card()
            case .table:
                // Tree covers the table until that view comes back.
                EmptyView()
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 16)
        .onAppear { showingInfo = true }
        .onChange(of: picked) { model.browserSelection = picked }
        .sheet(item: addingSheet) { target in
            AddToCollectionSheet(model: model, assetIDs: target.ids)
        }
        .sheet(item: $relating) { target in
            RelateFileSheet(model: model, sourceID: target.id)
        }
        .sheet(isPresented: $childContext) {
            NewContextSheet(kinds: contextState.kinds, language: model.language) { kindID, title in
                let parent = contextID
                Task { await model.createContext(kindID: kindID, title: title, parentID: parent) }
            }
        }
        .confirmationDialog(
            deletingSet.map { String(format: model.t(.deleteSetTitle), $0.name) } ?? model.t(.deleteSetTitle),
            isPresented: Binding(get: { deletingSet != nil }, set: { if !$0 { deletingSet = nil } })
        ) {
            Button(model.t(.delete), role: .destructive) {
                if let deletingSet { Task { await model.deleteCollection(deletingSet.id) } }
            }
        } message: {
            Text(model.t(.deleteSetMessage))
        }
        .confirmationDialog(
            deletingContext.map { String(format: model.t(.deleteNamed), $0.title) } ?? "",
            isPresented: Binding(get: { deletingContext != nil }, set: { if !$0 { deletingContext = nil } })
        ) {
            Button(model.t(.delete), role: .destructive) {
                if let deletingContext { Task { await model.deleteContext(deletingContext) } }
            }
        } message: {
            Text(model.t(.deleteContextMessage))
        }
        .inspector(isPresented: $showingInfo) {
            info
                .inspectorColumnWidth(min: 260, ideal: 320)
        }
    }

    private var header: some View {
        HStack {
            IdentityHeading(eyebrow: contextID == nil ? model.t(.sets) : model.t(.context),
                            title: title, subtitle: subtitle)
            Spacer()
            Button {
                showingInfo.toggle()
            } label: {
                Label(model.t(.info), systemImage: "info.circle")
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help(model.t(.infoHelp))
        }
        .identityHeader()
    }

    @ViewBuilder
    private var form: some View {
        if entries.isEmpty {
            MaterialEmptyState(title: model.t(.structureEmpty))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: CardMetrics.columns, spacing: 10) {
                    ForEach(entries) { entry in
                        entryCard(entry)
                    }
                }
                .padding(4)
            }
        }
    }

    private var tree: some View {
        Table(structureRows, children: \.children, selection: $picked, columnCustomization: $structureColumns) {
            TableColumn(model.t(.name)) { row in
                HStack(spacing: 7) {
                    if row.id.hasPrefix("file:"), let node = model.index.byID[String(row.id.dropFirst(5))] {
                        FileIcon(node: node, size: 16)
                    } else {
                        ItemIconView(symbol: row.symbol, image: row.image, color: row.tint, size: 16, fallback: row.fallback)
                    }
                    Text(row.title).lineLimit(1)
                }
            }
            .width(min: 180, ideal: 280)
            .customizationID("name")
            .disabledCustomizationBehavior(.visibility)
            TableColumn(model.t(.fileKind)) { row in
                Text(row.kind).foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 70, ideal: 140)
            .customizationID("kind")
            TableColumn(model.t(.contexts)) { row in
                Text(row.contexts).foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 80, ideal: 180)
            .customizationID("contexts")
            TableColumn(model.t(.roles)) { row in
                Text(roleText(row)).foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 60, ideal: 120)
            .customizationID("roles")
            .defaultVisibility(.hidden)
            TableColumn(model.t(.state)) { row in
                Text(stateText(row)).foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 60, ideal: 80)
            .customizationID("state")
            .defaultVisibility(.hidden)
            TableColumn(model.t(.size)) { row in
                Text(row.size).foregroundStyle(.secondary).monospacedDigit()
            }
            .width(min: 60, ideal: 80)
            .customizationID("size")
            TableColumn(model.t(.modified)) { row in
                if let date = row.modified {
                    Text(date, format: .dateTime.day().month(.abbreviated).year().hour().minute())
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else {
                    Text("—").foregroundStyle(.tertiary)
                }
            }
            .width(min: 90, ideal: 140)
            .customizationID("modified")
            TableColumn(model.t(.relations)) { row in
                Text(relationText(row)).foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 80, ideal: 180)
            .customizationID("relations")
            .defaultVisibility(.hidden)
            TableColumn(model.t(.features)) { row in
                Text(featureText(row)).foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 80, ideal: 180)
            .customizationID("features")
            .defaultVisibility(.hidden)
            TableColumn(model.t(.path)) { row in
                Text(pathText(row)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            .width(min: 120, ideal: 240)
            .customizationID("path")
            .defaultVisibility(.hidden)
        }
        .nativeSelectionAppearance(selection: picked)
        .contextMenu(forSelectionType: String.self) { ids in
            if let id = ids.first, let entry = entry(id) {
                entryMenu(entry)
            }
        } primaryAction: { ids in
            if let id = ids.first, let entry = entry(id) { open(entry) }
        }
        .scrollContentBackground(.hidden)
        .card()
    }

    private var structureRows: [StructureRow] {
        StructureRow.make(model: model, entries: entries, seen: [])
    }

    private func fileID(_ row: StructureRow) -> String? {
        row.id.hasPrefix("file:") ? String(row.id.dropFirst(5)) : nil
    }

    private func roleText(_ row: StructureRow) -> String {
        guard let id = fileID(row) else { return "—" }
        var seen = Set<String>()
        let names = (contextState.linksByAsset[id] ?? []).map { model.language.pick(en: $0.role.name, tr: $0.role.nameTR) }.filter { seen.insert($0).inserted }
        return names.isEmpty ? "—" : names.joined(separator: ", ")
    }

    private func stateText(_ row: StructureRow) -> String {
        guard let id = fileID(row) else { return "—" }
        switch contextState.archiveStates[id] ?? .unlinked {
        case .unlinked: return "—"
        case .active: return model.t(.active)
        case .archived: return model.t(.archived)
        }
    }

    private func relationText(_ row: StructureRow) -> String {
        if let id = fileID(row) {
            let text = contextState.assetRelationLabels[id]?.text(in: model.language) ?? ""
            return text.isEmpty ? "—" : text
        }
        if row.id.hasPrefix("ctx:") {
            let id = String(row.id.dropFirst(4))
            let labels = contextState.allRelations.filter { $0.sourceID == id || $0.targetID == id }.map { model.language.pick(en: $0.label, tr: $0.labelTR) }
            return labels.isEmpty ? "—" : labels.joined(separator: ", ")
        }
        if row.id.hasPrefix("set:") {
            let id = String(row.id.dropFirst(4))
            let labels = collectionState.relations.filter { $0.sourceID == id || $0.targetID == id }.map { model.language.pick(en: $0.label, tr: $0.labelTR) }
            return labels.isEmpty ? "—" : labels.joined(separator: ", ")
        }
        return "—"
    }

    private func featureText(_ row: StructureRow) -> String {
        let key: String?
        if let id = fileID(row) { key = "asset|\(id)" }
        else if row.id.hasPrefix("ctx:") { key = "context|\(row.id.dropFirst(4))" }
        else { key = nil }
        guard let key else { return "—" }
        let text = features.labels[key]?.text(in: model.language) ?? ""
        return text.isEmpty ? "—" : text
    }

    private func pathText(_ row: StructureRow) -> String {
        guard let id = fileID(row), let node = model.index.byID[id] else { return "—" }
        return node.path
    }

    private func entry(_ id: String) -> BrowseEntry? {
        if id.hasPrefix("set:"), let item = collectionState.item(String(id.dropFirst(4))) { return .collection(item) }
        if id.hasPrefix("ctx:"), let item = contextState.contexts.first(where: { $0.id == String(id.dropFirst(4)) }) { return .context(item) }
        if id.hasPrefix("file:"), let node = model.index.byID[String(id.dropFirst(5))] { return .file(node) }
        return nil
    }

    private func entryCard(_ entry: BrowseEntry) -> some View {
        let selected = picked.contains(entry.id)
        return HStack(alignment: .center, spacing: 10) {
            entryIcon(entry, size: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text(entryTitle(entry))
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(entryFacts(entry, language: model.language))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .help(entryFacts(entry, language: model.language))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(width: CardMetrics.width, height: CardMetrics.height, alignment: .leading)
        .clipped()
        .materialCard(selected: selected)
        .contentShape(RoundedRectangle(cornerRadius: Theme.smallRadius))
        .onTapGesture {
            if NSApp.currentEvent?.clickCount == 2 {
                open(entry)
            } else {
                pick(entry.id)
                if case .file = entry {} else { showingInfo = true }
            }
        }
        .contextMenu { entryMenu(entry) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entryTitle(entry))
        .accessibilityValue(entryFacts(entry, language: model.language))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            pick(entry.id)
            if case .file = entry {} else { showingInfo = true }
        }
        .accessibilityAction(named: Text(model.t(.open))) { open(entry) }
        .siriBrowseEntry(entry)
    }

    @ViewBuilder
    private func entryMenu(_ entry: BrowseEntry) -> some View {
        switch entry {
        case .collection(let item):
            Button(model.t(.viewDetails)) {
                picked = [entry.id]
                showingInfo = true
            }
            Button(model.t(.open)) { model.sidebarSelection = .collection(item.id) }
            Button(model.t(.deleteSet), role: .destructive) { deletingSet = item }
        case .context(let item):
            Button(model.t(.viewDetails)) {
                picked = [entry.id]
                showingInfo = true
            }
            Button(model.t(.open)) { model.sidebarSelection = .context(item.id) }
            Button(model.t(.newChildContext)) { childContext = true }
            Button(model.t(.deleteContext), role: .destructive) { deletingContext = item }
        case .file(let node):
            Button(model.t(.viewDetails)) {
                picked = [entry.id]
                showingInfo = true
            }
            Button(model.t(.open)) { onOpenFile(node) }
                .disabled(node.isMissing)
            Button(model.t(.relateFiles)) {
                let fileID = node.id
                DispatchQueue.main.async { relating = RowTarget(id: fileID) }
            }
            Button(model.t(.addToSet)) { adding = [node.id] }
            Button(model.t(.showInFinder)) {
                NSWorkspace.shared.activateFileViewerSelecting([node.url])
            }
            .disabled(node.isMissing)
            if case .collection(let setID) = selection {
                Button(model.t(.removeFromSet), role: .destructive) {
                    Task { await model.removeFromCollection(setID, kind: .asset, memberID: node.id) }
                }
            }
        }
    }

    @ViewBuilder
    private var info: some View {
        if let id = picked.first, let chosen = entry(id) {
            switch chosen {
            case .file(let node):
                AssetInspector(model: model, asset: node)
            case .context(let item):
                ContextDetailView(model: model, context: item, showsWindowTitle: false)
            case .collection(let item):
                CollectionEditorSheet(model: model, existing: item, parentID: item.parentID, embedded: true)
            }
        } else {
            containerInfo
        }
    }

    @ViewBuilder
    private var containerInfo: some View {
        switch selection {
        case .context(let id):
            if let context = contextState.contexts.first(where: { $0.id == id }) {
                ContextDetailView(model: model, context: context, showsWindowTitle: false)
            }
        case .collection(let id):
            if let collection = collectionState.item(id) {
                CollectionEditorSheet(model: model, existing: collection, parentID: collection.parentID, embedded: true)
            }
        default:
            EmptyView()
        }
    }

    private func open(_ entry: BrowseEntry) {
        switch entry {
        case .collection(let item): model.sidebarSelection = .collection(item.id)
        case .context(let item): model.sidebarSelection = .context(item.id)
        case .file(let node): onOpenFile(node)
        }
    }

    private func pick(_ id: String) {
        if NSEvent.modifierFlags.contains(.command) {
            if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
        } else {
            picked = [id]
        }
    }

    private var title: String {
        switch selection {
        case .context(let id): return contextState.contexts.first { $0.id == id }?.title ?? ""
        case .collection(let id): return collectionState.item(id)?.name ?? ""
        default: return ""
        }
    }

    private var subtitle: String? {
        if case .collection(let id) = selection {
            let text = collectionState.item(id)?.description ?? ""
            return text.isEmpty ? nil : text
        }
        return nil
    }

    private var contextID: String? {
        if case .context(let id) = selection { return id }
        return nil
    }

    private var addingSheet: Binding<IDList?> {
        Binding(get: { adding.map { IDList(ids: $0) } }, set: { adding = $0?.ids })
    }

}

struct RowTarget: Identifiable, Hashable {
    let id: String
}

private struct IDList: Identifiable {
    let ids: [String]
    var id: String { ids.joined(separator: "|") }
}

private func entryTitle(_ entry: BrowseEntry) -> String {
    switch entry {
    case .collection(let item): return item.name
    case .context(let item): return item.title
    case .file(let node): return node.name
    }
}

private func entryFacts(_ entry: BrowseEntry, language: AppLanguage) -> String {
    switch entry {
    case .collection(let item):
        return item.description
    case .context(let item):
        let kind = language.pick(en: item.kindName, tr: item.kindNameTR)
        let status = language.pick(en: item.status.name, tr: item.status.nameTR)
        return [kind, status].filter { !$0.isEmpty }.joined(separator: " · ")
    case .file(let node):
        var parts = [FileIcons.typeName(for: node, language: language)]
        if node.kind != .folder, let size = node.sizeBytes {
            parts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
        }
        if let date = node.modifiedAt {
            parts.append(date.formatted(.dateTime.day().month(.abbreviated).year()))
        }
        return parts.joined(separator: " · ")
    }
}

private func entryKind(_ entry: BrowseEntry) -> String {
    switch entry {
    case .collection: return ""
    case .context(let item): return item.kindName
    case .file(let node): return node.fileExtension
    }
}

private func entryLabel(_ entry: BrowseEntry) -> some View {
    HStack(spacing: 8) {
        entryIcon(entry, size: 16)
        Text(entryTitle(entry)).lineLimit(1)
    }
}

@ViewBuilder
private func entryIcon(_ entry: BrowseEntry, size: CGFloat) -> some View {
    switch entry {
    case .collection(let item):
        ItemIconView(symbol: item.iconSymbol, image: item.iconImage, size: size)
    case .context(let item):
        ItemIconView(
            symbol: item.iconSymbol.isEmpty ? item.symbol : item.iconSymbol,
            image: item.iconImage, color: item.color, size: size, fallback: item.symbol
        )
    case .file(let node):
        FileIcon(node: node, size: size)
    }
}

private struct StructureRow: Identifiable {
    let id: String
    let title: String
    let kind: String
    let contexts: String
    let size: String
    let modified: Date?
    let symbol: String
    let tint: String
    let image: Data?
    let fallback: String
    let model: AppModel
    let seen: Set<String>
    let next: [BrowseEntry]
    var children: [StructureRow]? {
        let rows = StructureRow.make(model: model, entries: next, seen: seen)
        return rows.isEmpty ? nil : rows
    }

    static func make(model: AppModel, entries: [BrowseEntry], seen: Set<String>) -> [StructureRow] {
        entries.compactMap { entry in
            guard !seen.contains(entry.id) else { return nil }
            let nextSeen = seen.union([entry.id])
            return StructureRow(
                id: entry.id,
                title: entryTitle(entry),
                kind: kindLabel(entry, language: model.language),
                contexts: contextLabel(entry, model: model),
                size: sizeLabel(entry),
                modified: modified(entry),
                symbol: symbol(entry),
                tint: tint(entry),
                image: image(entry),
                fallback: fallback(entry),
                model: model,
                seen: nextSeen,
                next: childEntries(model: model, entry: entry)
            )
        }
    }

    private static func childEntries(model: AppModel, entry: BrowseEntry) -> [BrowseEntry] {
        switch entry {
        case .collection(let item):
            return model.entries(in: .collection(item.id))
        case .context(let item):
            return model.entries(in: .context(item.id))
        case .file(let node) where node.kind == .folder:
            return model.children(of: node.id).map { .file($0) }
        case .file:
            return []
        }
    }

    private static func kindLabel(_ entry: BrowseEntry, language: AppLanguage) -> String {
        switch entry {
        case .collection: return language.pick(en: "Set", tr: "Küme")
        case .context(let item): return language.pick(en: item.kindName, tr: item.kindNameTR)
        case .file(let node): return FileIcons.typeName(for: node, language: language)
        }
    }

    private static func contextLabel(_ entry: BrowseEntry, model: AppModel) -> String {
        guard case .file(let node) = entry else { return "—" }
        let titles = (model.contextState.linksByAsset[node.id] ?? []).map(\.context.title)
        var seen = Set<String>()
        let unique = titles.filter { seen.insert($0).inserted }
        return unique.isEmpty ? "—" : unique.joined(separator: ", ")
    }

    private static func sizeLabel(_ entry: BrowseEntry) -> String {
        guard case .file(let node) = entry, node.kind != .folder, let size = node.sizeBytes else { return "—" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    private static func modified(_ entry: BrowseEntry) -> Date? {
        if case .file(let node) = entry { return node.modifiedAt }
        return nil
    }

    private static func symbol(_ entry: BrowseEntry) -> String {
        switch entry {
        case .collection(let item): return item.iconSymbol
        case .context(let item): return item.iconSymbol.isEmpty ? item.symbol : item.iconSymbol
        case .file: return ""
        }
    }

    private static func tint(_ entry: BrowseEntry) -> String {
        if case .context(let item) = entry { return item.color }
        return ContextKind.defaultColor
    }

    private static func image(_ entry: BrowseEntry) -> Data? {
        switch entry {
        case .collection(let item): return item.iconImage
        case .context(let item): return item.iconImage
        case .file: return nil
        }
    }

    private static func fallback(_ entry: BrowseEntry) -> String {
        switch entry {
        case .collection: return IconChoices.setSymbol
        case .context(let item): return item.symbol
        case .file: return "doc"
        }
    }
}

struct IconOwner: Identifiable {
    enum Kind { case context, collection }
    let kind: Kind
    let ownerID: String
    var id: String { "\(kind == .context ? "ctx" : "set"):\(ownerID)" }
}

struct IconPickerSheet: View {
    @ObservedObject var model: AppModel
    let owner: IconOwner
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.t(.chooseIcon)).font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 36), spacing: 8)], spacing: 8) {
                ForEach(IconChoices.symbols, id: \.self) { symbol in
                    Button {
                        Task { await apply(symbol: symbol, image: nil) }
                    } label: {
                        ItemIconView(symbol: symbol, size: 28)
                    }
                    .buttonStyle(.plain)
                    .help(symbol)
                }
            }
            HStack {
                Button(model.t(.iconFromFile), action: pickFile)
                Spacer()
                Button(model.t(.clearIcon)) {
                    Task { await apply(symbol: "", image: nil) }
                }
                Button(model.t(.cancel)) { dismiss() }
            }
        }
        .padding(16)
        .frame(width: 360)
    }

    private func pickFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.png, .jpeg, .gif, .heic, .icns, .tiff, .webP]
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        guard let image = iconPNG(data) else {
            model.actionError = "iconTooLarge"
            return
        }
        Task { await apply(symbol: "", image: image) }
    }

    private func apply(symbol: String, image: Data?) async {
        switch owner.kind {
        case .context: await model.setContextIcon(owner.ownerID, symbol: symbol, image: image)
        case .collection: await model.setCollectionIcon(owner.ownerID, symbol: symbol, image: image)
        }
        dismiss()
    }
}

private func iconPNG(_ data: Data) -> Data? {
    guard let image = NSImage(data: data) else { return nil }
    let side: CGFloat = 128
    let canvas = NSImage(size: NSSize(width: side, height: side))
    canvas.lockFocus()
    image.draw(in: NSRect(x: 0, y: 0, width: side, height: side), from: .zero, operation: .copy, fraction: 1)
    canvas.unlockFocus()
    guard let tiff = canvas.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]),
          png.count <= 500_000 else { return nil }
    return png
}

// MARK: - Sheets

struct CollectionEditorSheet: View {
    @ObservedObject var model: AppModel
    var existing: CollectionItem?
    var parentID: String?
    var embedded = false
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var about: String
    @State private var pickingIcon = false

    init(model: AppModel, existing: CollectionItem? = nil, parentID: String? = nil, embedded: Bool = false) {
        self.model = model
        self.existing = existing
        self.parentID = parentID
        self.embedded = embedded
        _name = State(initialValue: existing?.name ?? "")
        _about = State(initialValue: existing?.description ?? "")
    }

    var body: some View {
        Form {
            TextField(model.t(.name), text: $name)
            TextField(model.t(.setDescription), text: $about, axis: .vertical)
                .lineLimit(3...6)
            if existing != nil {
                Button(model.t(.chooseIcon)) { pickingIcon = true }
            }
            Button(model.t(.save)) { save() }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if !embedded {
                Button(model.t(.cancel)) { dismiss() }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 380, minHeight: embedded ? 180 : 220)
        .safeAreaInset(edge: .top) {
            if !embedded {
                IdentityHeading(eyebrow: model.t(.sets), title: existing?.name ?? model.t(.newSet))
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20)
            }
        }
        .sheet(isPresented: $pickingIcon) {
            if let existing {
                IconPickerSheet(model: model, owner: IconOwner(kind: .collection, ownerID: existing.id))
            }
        }
    }

    private func save() {
        let name = name
        let about = about
        let parentID = parentID
        Task {
            if let existing {
                var updated = existing
                updated.name = name
                updated.description = about
                await model.updateCollection(updated)
            } else {
                await model.createCollection(name: name, description: about, parentID: parentID)
            }
            dismiss()
        }
    }
}

struct AddToCollectionSheet: View {
    @ObservedObject var model: AppModel
    @EnvironmentObject private var collectionState: CollectionsModel
    let assetIDs: [String]
    var contextIDs: [String] = []
    @Environment(\.dismiss) private var dismiss
    @State private var collectionID: String?
    @State private var descendants = false

    private var hasFolder: Bool {
        assetIDs.contains { model.index.byID[$0]?.kind == .folder }
    }

    var body: some View {
        Form {
            Picker(model.t(.sets), selection: $collectionID) {
                Text(model.t(.choose)).tag(String?.none)
                ForEach(collectionState.collections) { collection in
                    Text(collection.name).tag(Optional(collection.id))
                }
            }
            if hasFolder {
                Toggle(model.t(.includeDescendants), isOn: $descendants)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 380, minHeight: 180)
        .safeAreaInset(edge: .bottom) {
            SheetActions(
                cancelTitle: model.t(.cancel),
                confirmTitle: model.t(.add),
                confirmDisabled: collectionID == nil,
                onCancel: { dismiss() },
                onConfirm: {
                    guard let collectionID else { return }
                    let ids = assetIDs
                    let contexts = contextIDs
                    let descendants = descendants
                    Task {
                        await model.addToCollection(collectionID, contexts: contexts, assets: ids, descendants: descendants)
                        dismiss()
                    }
                }
            )
            .padding()
        }
    }
}

struct RelateFileSheet: View {
    @ObservedObject var model: AppModel
    @EnvironmentObject private var contextState: ContextsModel
    @EnvironmentObject private var collectionState: CollectionsModel
    let sourceID: String
    @Environment(\.dismiss) private var dismiss
    @State private var typeID: String?
    @State private var query = ""
    @State private var hits: [FileNode] = []
    @State private var chosenID: String?
    @State private var chosen: FileNode?
    @State private var note = ""
    @State private var didSearch = false
    @State private var scope = ObjectScope.workspaces
    @State private var scopeID: String?

    private enum ObjectScope: String, CaseIterable, Identifiable {
        case workspaces, set, context
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Picker(model.t(.relation), selection: $typeID) {
                    Text(model.t(.choose)).tag(String?.none)
                    ForEach(contextState.relationTypes) { type in
                        Text(model.language.pick(en: type.label, tr: type.labelTR)).tag(Optional(type.id))
                    }
                }
                LabeledContent(model.t(.object)) {
                    if let chosen {
                        Text(chosen.name).lineLimit(1)
                    } else {
                        Text(model.t(.noObjectSelected)).foregroundStyle(.secondary)
                    }
                }
                TextField(model.t(.relationNote), text: $note, axis: .vertical)
                    .lineLimit(1...3)
                Picker(model.t(.lookIn), selection: $scope) {
                    Text(model.t(.allWorkspaces)).tag(ObjectScope.workspaces)
                    Text(model.t(.sets)).tag(ObjectScope.set)
                    Text(model.t(.contexts)).tag(ObjectScope.context)
                }
                if scope == .set {
                    Picker(model.t(.sets), selection: $scopeID) {
                        Text(model.t(.choose)).tag(String?.none)
                        ForEach(collectionState.collections) { collection in
                            Text(collection.name).tag(Optional(collection.id))
                        }
                    }
                }
                if scope == .context {
                    Picker(model.t(.contexts), selection: $scopeID) {
                        Text(model.t(.choose)).tag(String?.none)
                        ForEach(contextState.contexts) { context in
                            Text(context.title).tag(Optional(context.id))
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                MaterialSearchField(prompt: model.t(.typeToSearch), clearLabel: model.t(.clearSearch),
                                    text: $query, onSubmit: runSearch)
                Button(model.t(.searchFiles), action: runSearch)
                    .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
            List(hits, selection: $chosenID) { node in
                HStack {
                    FileIcon(node: node, size: 16)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(node.name).lineLimit(1)
                        Text(node.path).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    if chosen?.id == node.id {
                        Image(systemName: "checkmark")
                    }
                }
                .tag(node.id)
            }
            .nativeSelectionAppearance(selection: chosenID)
            .frame(height: 220)
            .overlay {
                if hits.isEmpty {
                    Text(didSearch ? model.t(.noMatches) : model.t(.typeToSearch))
                        .foregroundStyle(.secondary)
                        .allowsHitTesting(false)
                }
            }
            SheetActions(
                cancelTitle: model.t(.cancel),
                confirmTitle: model.t(.link),
                confirmDisabled: typeID == nil || chosen == nil,
                confirmsOnReturn: false,
                onCancel: { dismiss() },
                onConfirm: {
                    guard let typeID, let chosen else { return }
                    let note = note
                    Task {
                        await model.relateAssets(sourceID, typeID: typeID, to: chosen.id, note: note)
                        dismiss()
                    }
                }
            )
            .padding()
        }
        .frame(minWidth: 480, minHeight: 560)
        .onAppear { if typeID == nil { typeID = contextState.relationTypes.first?.id } }
        .onChange(of: scope) { scopeID = nil; hits = []; didSearch = false }
        .onChange(of: scopeID) { runSearch() }
        .onChange(of: query) { runSearch() }
        .onChange(of: chosenID) { _, id in
            if let id, let node = hits.first(where: { $0.id == id }) { chosen = node }
        }
    }

    private func runSearch() {
        let query = query
        let sourceID = sourceID
        let scope = scope
        let scopeID = scopeID
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if scope != .workspaces, scopeID == nil, trimmed.isEmpty {
            hits = []
            didSearch = false
            return
        }
        if scope == .workspaces, trimmed.isEmpty {
            hits = []
            didSearch = false
            return
        }
        didSearch = true
        Task { @MainActor in
            let found = await model.searchObjects(
                name: query,
                collectionID: scope == .set ? scopeID : nil,
                contextID: scope == .context ? scopeID : nil,
                excluding: sourceID
            )
            guard query == self.query, scope == self.scope, scopeID == self.scopeID else { return }
            hits = found
            if let chosen, found.contains(where: { $0.id == chosen.id }) {
                chosenID = chosen.id
            }
        }
    }
}

struct RelateCollectionSheet: View {
    @ObservedObject var model: AppModel
    @EnvironmentObject private var contextState: ContextsModel
    @EnvironmentObject private var collectionState: CollectionsModel
    let sourceID: String
    @Environment(\.dismiss) private var dismiss
    @State private var typeID: String?
    @State private var targetID: String?

    var body: some View {
        Form {
            Picker(model.t(.relation), selection: $typeID) {
                Text(model.t(.choose)).tag(String?.none)
                ForEach(contextState.relationTypes) { type in
                    Text(model.language.pick(en: type.label, tr: type.labelTR)).tag(Optional(type.id))
                }
            }
            Picker(model.t(.sets), selection: $targetID) {
                Text(model.t(.choose)).tag(String?.none)
                ForEach(collectionState.collections.filter { $0.id != sourceID }) { collection in
                    Text(collection.name).tag(Optional(collection.id))
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 380, minHeight: 200)
        .onAppear { if typeID == nil { typeID = contextState.relationTypes.first?.id } }
        .safeAreaInset(edge: .bottom) {
            SheetActions(
                cancelTitle: model.t(.cancel),
                confirmTitle: model.t(.link),
                confirmDisabled: typeID == nil || targetID == nil,
                onCancel: { dismiss() },
                onConfirm: {
                    guard let typeID, let targetID else { return }
                    Task {
                        await model.relateCollections(sourceID, typeID: typeID, to: targetID)
                        dismiss()
                    }
                }
            )
            .padding()
        }
    }
}
