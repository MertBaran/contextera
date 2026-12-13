import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Browser

/// Form, Tree and Graph for one set or one context. Its children are the rows, the way a folder's children are.
struct StructureBrowser: View {
    @ObservedObject var model: AppModel
    let selection: SidebarSelection
    let onOpenFile: (FileNode) -> Void

    @State private var picked = Set<String>()
    @State private var adding: [String]?
    @State private var relating: String?
    @State private var childContext = false
    @State private var showingInfo = false

    private var entries: [BrowseEntry] { model.entries(in: selection) }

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
                    focusContextIDs: model.graphContextIDs(for: selection),
                    onOpenAsset: onOpenFile
                )
                .card()
            case .table:
                // Tree covers the table until that view comes back.
                EmptyView()
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 16)
        .onChange(of: picked) { model.browserSelection = picked }
        .sheet(item: addingSheet) { target in
            AddToCollectionSheet(model: model, assetIDs: target.ids)
        }
        .sheet(item: relatingSheet) { target in
            RelateFileSheet(model: model, sourceID: target.id)
        }
        .sheet(isPresented: $childContext) {
            NewContextSheet(kinds: model.kinds, language: model.language) { kindID, title in
                let parent = contextID
                Task { await model.createContext(kindID: kindID, title: title, parentID: parent) }
            }
        }
        .inspector(isPresented: $showingInfo) {
            info
                .inspectorColumnWidth(min: 260, ideal: 320)
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.idea(24, weight: .semibold))
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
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
    }

    @ViewBuilder
    private var form: some View {
        if entries.isEmpty {
            ContentUnavailableView(model.t(.structureEmpty), systemImage: "square.stack")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 340), spacing: 10)], spacing: 10) {
                    ForEach(entries) { entry in
                        entryCard(entry)
                    }
                }
                .padding(4)
            }
        }
    }

    private var tree: some View {
        Table(structureRows, children: \.children, selection: $picked) {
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
            TableColumn(model.t(.fileKind)) { row in
                Text(row.kind).foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 70, ideal: 140)
            TableColumn(model.t(.contexts)) { row in
                Text(row.contexts).foregroundStyle(.secondary).lineLimit(1)
            }
            .width(min: 80, ideal: 180)
            TableColumn(model.t(.size)) { row in
                Text(row.size).foregroundStyle(.secondary).monospacedDigit()
            }
            .width(min: 60, ideal: 80)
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
        }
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

    private func entry(_ id: String) -> BrowseEntry? {
        if id.hasPrefix("set:"), let item = model.collection(String(id.dropFirst(4))) { return .collection(item) }
        if id.hasPrefix("ctx:"), let item = model.contexts.first(where: { $0.id == String(id.dropFirst(4)) }) { return .context(item) }
        if id.hasPrefix("file:"), let node = model.index.byID[String(id.dropFirst(5))] { return .file(node) }
        return nil
    }

    private func entryCard(_ entry: BrowseEntry) -> some View {
        let selected = picked.contains(entry.id)
        return HStack(alignment: .top, spacing: 10) {
            entryIcon(entry, size: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(entryTitle(entry))
                    .font(.body.weight(.medium))
                    .lineLimit(2)
                Text(entryKind(entry))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 72, alignment: .leading)
        .background(selected ? Theme.accentSoft : Theme.surface, in: RoundedRectangle(cornerRadius: Theme.smallRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.smallRadius, style: .continuous)
                .strokeBorder(selected ? Theme.accent : Theme.hairline, lineWidth: selected ? 1.5 : 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: Theme.smallRadius))
        .onTapGesture(count: 2) { open(entry) }
        .onTapGesture { pick(entry.id) }
        .contextMenu { entryMenu(entry) }
    }

    @ViewBuilder
    private func entryMenu(_ entry: BrowseEntry) -> some View {
        switch entry {
        case .collection(let item):
            Button(model.t(.open)) { model.sidebarSelection = .collection(item.id) }
            Button(model.t(.delete), role: .destructive) { Task { await model.deleteCollection(item.id) } }
        case .context(let item):
            Button(model.t(.open)) { model.sidebarSelection = .context(item.id) }
            Button(model.t(.newChildContext)) { childContext = true }
            Button(model.t(.deleteContext), role: .destructive) { Task { await model.deleteContext(item) } }
        case .file(let node):
            Button(model.t(.open)) { onOpenFile(node) }
                .disabled(node.isMissing)
            Button(model.t(.relateFiles)) { relating = node.id }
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
        switch selection {
        case .context(let id):
            if let context = model.contexts.first(where: { $0.id == id }) {
                ContextDetailView(model: model, context: context, showsWindowTitle: false)
            }
        case .collection(let id):
            if let collection = model.collection(id) {
                CollectionEditorSheet(model: model, existing: collection, parentID: collection.parentID)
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
        case .context(let id): return model.contexts.first { $0.id == id }?.title ?? ""
        case .collection(let id): return model.collection(id)?.name ?? ""
        default: return ""
        }
    }

    private var subtitle: String? {
        if case .collection(let id) = selection {
            let text = model.collection(id)?.description ?? ""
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

    private var relatingSheet: Binding<IDBox?> {
        Binding(get: { relating.map { IDBox(id: $0) } }, set: { relating = $0?.id })
    }

}

private struct IDList: Identifiable {
    let ids: [String]
    var id: String { ids.joined(separator: "|") }
}

private struct IDBox: Identifiable {
    let id: String
}

private func entryTitle(_ entry: BrowseEntry) -> String {
    switch entry {
    case .collection(let item): return item.name
    case .context(let item): return item.title
    case .file(let node): return node.name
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
        let titles = (model.linksByAsset[node.id] ?? []).map(\.context.title)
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
        case .collection: return "square.stack"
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
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var about: String
    @State private var pickingIcon = false

    init(model: AppModel, existing: CollectionItem? = nil, parentID: String? = nil) {
        self.model = model
        self.existing = existing
        self.parentID = parentID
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
        }
        .formStyle(.grouped)
        .frame(minWidth: 380, minHeight: 220)
        .sheet(isPresented: $pickingIcon) {
            if let existing {
                IconPickerSheet(model: model, owner: IconOwner(kind: .collection, ownerID: existing.id))
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(model.t(.cancel)) { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(model.t(.save)) { save() }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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
                ForEach(model.collections) { collection in
                    Text(collection.name).tag(Optional(collection.id))
                }
            }
            if hasFolder {
                Toggle(model.t(.includeDescendants), isOn: $descendants)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 380, minHeight: 180)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(model.t(.cancel)) { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(model.t(.add)) {
                    guard let collectionID else { return }
                    let ids = assetIDs
                    let contexts = contextIDs
                    let descendants = descendants
                    Task {
                        await model.addToCollection(collectionID, contexts: contexts, assets: ids, descendants: descendants)
                        dismiss()
                    }
                }
                .disabled(collectionID == nil)
            }
        }
    }
}

struct RelateFileSheet: View {
    @ObservedObject var model: AppModel
    let sourceID: String
    @Environment(\.dismiss) private var dismiss
    @State private var typeID: String?
    @State private var query = ""
    @State private var hits: [FileNode] = []
    @State private var targetID: String?

    var body: some View {
        Form {
            Picker(model.t(.relation), selection: $typeID) {
                Text(model.t(.choose)).tag(String?.none)
                ForEach(model.relationTypes) { type in
                    Text(model.language.pick(en: type.label, tr: type.labelTR)).tag(Optional(type.id))
                }
            }
            HStack {
                TextField(model.t(.searchFiles), text: $query)
                    .onSubmit(search)
                Button(model.t(.searchFiles), action: search)
            }
            ForEach(hits) { node in
                Button {
                    targetID = node.id
                } label: {
                    HStack {
                        FileIcon(node: node, size: 16)
                        Text(node.name).lineLimit(1)
                        Spacer()
                        if targetID == node.id {
                            Image(systemName: "checkmark")
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 420, minHeight: 320)
        .onAppear { if typeID == nil { typeID = model.relationTypes.first?.id } }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(model.t(.cancel)) { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(model.t(.link)) {
                    guard let typeID, let targetID else { return }
                    Task {
                        await model.relateAssets(sourceID, typeID: typeID, to: targetID)
                        dismiss()
                    }
                }
                .disabled(typeID == nil || targetID == nil)
            }
        }
    }

    private func search() {
        hits = model.files(matching: query).filter { $0.id != sourceID }
    }
}

struct RelateCollectionSheet: View {
    @ObservedObject var model: AppModel
    let sourceID: String
    @Environment(\.dismiss) private var dismiss
    @State private var typeID: String?
    @State private var targetID: String?

    var body: some View {
        Form {
            Picker(model.t(.relation), selection: $typeID) {
                Text(model.t(.choose)).tag(String?.none)
                ForEach(model.relationTypes) { type in
                    Text(model.language.pick(en: type.label, tr: type.labelTR)).tag(Optional(type.id))
                }
            }
            Picker(model.t(.sets), selection: $targetID) {
                Text(model.t(.choose)).tag(String?.none)
                ForEach(model.collections.filter { $0.id != sourceID }) { collection in
                    Text(collection.name).tag(Optional(collection.id))
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 380, minHeight: 200)
        .onAppear { if typeID == nil { typeID = model.relationTypes.first?.id } }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button(model.t(.cancel)) { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(model.t(.link)) {
                    guard let typeID, let targetID else { return }
                    Task {
                        await model.relateCollections(sourceID, typeID: typeID, to: targetID)
                        dismiss()
                    }
                }
                .disabled(typeID == nil || targetID == nil)
            }
        }
    }
}
