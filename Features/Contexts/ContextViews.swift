import SwiftUI

struct NewContextSheet: View {
    let kinds: [ContextKind]
    let language: AppLanguage
    let onCreate: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var kindID: String?
    @State private var title = ""

    var body: some View {
        Form {
            KindPicker(kinds: kinds, language: language, kindID: $kindID)
            TextField(L10n.text(.title, language), text: $title, prompt: Text(L10n.text(.titlePrompt, language)))
                .accessibilityIdentifier("context-title")
        }
        .formStyle(.grouped)
        .frame(minWidth: 380)
        .safeAreaInset(edge: .top) {
            IdentityHeading(eyebrow: L10n.text(.context, language), title: L10n.text(.newContext, language))
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20)
        }
        .safeAreaInset(edge: .bottom) {
            SheetActions(
                cancelTitle: L10n.text(.cancel, language),
                confirmTitle: L10n.text(.create, language),
                confirmDisabled: kindID == nil || title.trimmingCharacters(in: .whitespaces).isEmpty,
                onCancel: { dismiss() },
                onConfirm: {
                    guard let kindID else { return }
                    onCreate(kindID, title)
                    dismiss()
                }
            )
            .padding()
        }
    }
}

/// Picks a kind and defaults to the first one.
struct KindPicker: View {
    let kinds: [ContextKind]
    let language: AppLanguage
    @Binding var kindID: String?

    var body: some View {
        Picker(L10n.text(.kind, language), selection: $kindID) {
            ForEach(kinds) { kind in
                Label(language.pick(en: kind.name, tr: kind.nameTR), systemImage: kind.symbol).tag(Optional(kind.id))
            }
        }
        .onAppear { selectDefaultKind() }
        .onChange(of: kinds.first?.id) { _, _ in selectDefaultKind() }
    }

    private func selectDefaultKind() {
        if kindID == nil || !kinds.contains(where: { $0.id == kindID }) {
            kindID = kinds.first?.id
        }
    }
}

struct ContextDetailView: View {
    @ObservedObject var model: AppModel
    @EnvironmentObject private var contextState: ContextsModel
    let context: ContextItem
    /// When set, related contexts open here instead of the sidebar. The graph uses this to grow the map.
    var onOpenContext: ((String) -> Void)? = nil
    var showsWindowTitle: Bool = true

    @State private var title: String
    @State private var relationTypeID: String?
    @State private var relationTarget: String?
    @State private var confirmingDelete = false
    @State private var loaded: ContextDetail?
    @State private var pickingIcon = false

    init(model: AppModel, context: ContextItem, onOpenContext: ((String) -> Void)? = nil, showsWindowTitle: Bool = true) {
        self.model = model
        self.context = context
        self.onOpenContext = onOpenContext
        self.showsWindowTitle = showsWindowTitle
        _title = State(initialValue: context.title)
    }

    private var detail: ContextDetail? { loaded }

    var body: some View {
        Form {
            Section {
                HStack {
                    ItemIconView(
                        symbol: context.iconSymbol.isEmpty ? context.symbol : context.iconSymbol,
                        image: context.iconImage, color: context.color, size: 28, fallback: context.symbol
                    )
                    TextField(model.t(.title), text: $title)
                        .onSubmit(saveTitle)
                    Button(model.t(.chooseIcon)) { pickingIcon = true }
                }
                LabeledContent(model.t(.kind)) {
                    Label(model.language.pick(en: context.kindName, tr: context.kindNameTR), systemImage: context.symbol)
                }
                Picker(model.t(.status), selection: Binding(
                    get: { context.status.id },
                    set: { id in
                        guard let status = contextState.kind(context.kindID)?.statuses.first(where: { $0.id == id }) else { return }
                        var updated = context
                        updated.status = status
                        Task { await model.updateContext(updated) }
                    }
                )) {
                    ForEach(contextState.kind(context.kindID)?.statuses ?? [context.status]) { status in
                        Text(Self.statusTitle(status, model.language)).tag(status.id)
                    }
                }
            }

            Section(model.t(.assets)) {
                if let links = detail?.links, !links.isEmpty {
                    ForEach(links) { link in
                        AssetLinkRow(link: link, language: model.language) {
                            Task { await model.unlink(link) }
                        }
                    }
                } else {
                    Text(model.t(.noAssets))
                        .foregroundStyle(.secondary)
                }
            }

            Section(model.t(.relationsSection)) {
                ForEach(detail?.relations ?? []) { relation in
                    HStack {
                        Text(model.language.pick(en: relation.label, tr: relation.labelTR))
                            .foregroundStyle(.secondary)
                        Button(relation.other.title) {
                            if let onOpenContext {
                                onOpenContext(relation.other.id)
                            } else {
                                model.sidebarSelection = .context(relation.other.id)
                            }
                        }
                        .buttonStyle(.link)
                        Spacer()
                        RemoveButton(help: model.t(.removeRelation)) {
                            Task { await model.unrelate(relation) }
                        }
                    }
                }

                let others = contextState.contexts.filter { $0.id != context.id }
                if others.isEmpty {
                    Text(model.t(.noOtherContext))
                        .foregroundStyle(.secondary)
                } else {
                    HStack {
                        Picker(model.t(.relation), selection: $relationTypeID) {
                            Text(model.t(.relationPlaceholder)).tag(String?.none)
                            ForEach(contextState.relationTypes) { type in
                                Text(model.language.pick(en: type.label, tr: type.labelTR)).tag(Optional(type.id))
                            }
                        }
                        .labelsHidden()
                        Picker(model.t(.context), selection: $relationTarget) {
                            Text(model.t(.choose)).tag(String?.none)
                            ForEach(others) { other in
                                Text(other.title).tag(Optional(other.id))
                            }
                        }
                        .labelsHidden()
                        Button(model.t(.add)) {
                            guard let relationTarget, let relationTypeID else { return }
                            Task { await model.relateSelected(typeID: relationTypeID, to: relationTarget) }
                            self.relationTarget = nil
                        }
                        .disabled(relationTarget == nil || relationTypeID == nil)
                    }
                }
            }

            Section(model.t(.features)) {
                FeatureAssignmentList(model: model, owner: .context, ownerID: context.id)
            }

            Section(model.t(.metadata)) {
                MetadataEditor(entries: detail?.metadata ?? [], language: model.language) { key, value in
                    Task {
                        await model.setMetadata(.context, context.id, key: key, value: value)
                        loaded = await model.contextRecord(context.id)
                    }
                }
            }

            Section {
                Button(model.t(.deleteContextButton), role: .destructive) {
                    confirmingDelete = true
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(showsWindowTitle ? context.title : "")
        .sheet(isPresented: $pickingIcon) {
            IconPickerSheet(model: model, owner: IconOwner(kind: .context, ownerID: context.id))
        }
        .task(id: "\(context.id)|\(contextState.revision)") {
            loaded = await model.contextRecord(context.id)
        }
        .onDisappear(perform: saveTitle)
        .confirmationDialog(String(format: model.t(.deleteNamed), context.title), isPresented: $confirmingDelete) {
            Button(model.t(.delete), role: .destructive) {
                Task { await model.deleteContext(context) }
            }
        } message: {
            Text(model.t(.deleteContextMessage))
        }
    }

    private static func statusTitle(_ status: ContextStatus, _ language: AppLanguage) -> String {
        let name = language.pick(en: status.name, tr: status.nameTR)
        return status.isClosed ? "\(name) (\(L10n.text(.closedMark, language)))" : name
    }

    private func saveTitle() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != context.title else { return }
        var updated = context
        updated.title = trimmed
        Task { await model.updateContext(updated) }
    }
}

private struct AssetLinkRow: View {
    let link: AssetLink
    let language: AppLanguage
    let onUnlink: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: link.asset.kind == .folder ? "folder" : "doc")
            VStack(alignment: .leading, spacing: 2) {
                Text(link.asset.name)
                    .strikethrough(link.asset.isMissing)
                Text(link.asset.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            RoleBadge(role: link.role, language: language)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([link.asset.url])
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.borderless)
            .disabled(link.asset.isMissing)
            .help(L10n.text(.showInFinder, language))
            .accessibilityLabel(L10n.text(.showInFinder, language))
            RemoveButton(help: L10n.text(.unlink, language), action: onUnlink)
        }
    }
}

struct LinkAssetsSheet: View {
    @ObservedObject var model: AppModel
    @EnvironmentObject private var contextState: ContextsModel
    let assetIDs: [String]
    @Environment(\.dismiss) private var dismiss

    @State private var contextIDs = Set<String>()
    @State private var includeDescendants = false
    @State private var roleID: String?
    @State private var newContextKindID: String?
    @State private var newContextTitle = ""
    @State private var newRoleEnglish = ""
    @State private var newRoleTurkish = ""
    @State private var newRoleKeeps = false

    var body: some View {
        Form {
            Section {
                ForEach(contextState.contexts) { context in
                    Toggle(isOn: Binding(
                        get: { contextIDs.contains(context.id) },
                        set: { on in
                            if on { contextIDs.insert(context.id) } else { contextIDs.remove(context.id) }
                        }
                    )) {
                        Label(context.title, systemImage: context.symbol)
                    }
                }
                if assetIDs.contains(where: { model.index.byID[$0]?.kind == .folder }) {
                    Toggle(model.t(.includeDescendants), isOn: $includeDescendants)
                }
                Picker(model.t(.role), selection: $roleID) {
                    ForEach(contextState.roles) { role in
                        Text(model.language.pick(en: role.name, tr: role.nameTR)).tag(Optional(role.id))
                    }
                }
                .onAppear {
                    if roleID == nil { roleID = contextState.roles.first?.id }
                }
            } header: {
                Text(assetIDs.count == 1 ? model.t(.oneItem) : String(format: model.t(.itemsCount), assetIDs.count.formatted()))
            }

            Section(model.t(.newContextSection)) {
                KindPicker(kinds: contextState.kinds, language: model.language, kindID: $newContextKindID)
                HStack {
                    TextField(model.t(.title), text: $newContextTitle)
                    Button(model.t(.create)) {
                        guard let newContextKindID else { return }
                        Task {
                            if let created = await model.createContext(kindID: newContextKindID, title: newContextTitle, select: false) {
                                contextIDs.insert(created.id)
                                newContextTitle = ""
                            }
                        }
                    }
                    .disabled(newContextTitle.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }

            Section(model.t(.newRoleSection)) {
                TranslationField(model: model, label: model.t(.name), english: $newRoleEnglish, turkish: $newRoleTurkish)
                HStack {
                    Toggle(model.t(.keepActive), isOn: $newRoleKeeps)
                    Spacer()
                    Button(model.t(.add)) {
                        let english = newRoleEnglish
                        let turkish = newRoleTurkish
                        Task {
                            if let role = await model.createRole(en: english, tr: turkish, archiveBehavior: newRoleKeeps ? .keep : .follow) {
                                roleID = role.id
                                newRoleEnglish = ""
                                newRoleTurkish = ""
                            }
                        }
                    }
                    .disabled(!model.language.hasText(en: newRoleEnglish, tr: newRoleTurkish))
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 440, minHeight: 420)
        .safeAreaInset(edge: .bottom) {
            SheetActions(
                cancelTitle: model.t(.cancel),
                confirmTitle: model.t(.link),
                confirmDisabled: contextIDs.isEmpty || roleID == nil,
                onCancel: { dismiss() },
                onConfirm: {
                    guard let roleID, !contextIDs.isEmpty else { return }
                    let ids = model.expanding(assetIDs, descendants: includeDescendants)
                    let targets = Array(contextIDs)
                    Task {
                        await model.link(assetIDs: ids, to: targets, role: roleID)
                        dismiss()
                    }
                }
            )
            .padding()
        }
    }
}

struct AssetInspector: View {
    @ObservedObject var model: AppModel
    @EnvironmentObject private var contextState: ContextsModel
    let asset: FileNode
    var onOpenContext: ((String) -> Void)? = nil
    @State private var detail: AssetDetail?
    @State private var relations: [AssetRelation] = []
    @State private var relating = false
    @State private var linking = false
    @State private var addingToSet = false

    var body: some View {
        Form {
            Section {
                LabeledContent(model.t(.name), value: asset.name)
                LabeledContent(model.t(.state)) {
                    ArchiveStateLabel(state: contextState.archiveStates[asset.id] ?? .unlinked, language: model.language)
                }
            }

            Section(model.t(.contextsSection)) {
                if let links = detail?.links, !links.isEmpty {
                    ForEach(links) { link in
                        HStack {
                            Button {
                                if let onOpenContext {
                                    onOpenContext(link.context.id)
                                } else {
                                    model.sidebarSelection = .context(link.context.id)
                                }
                            } label: {
                                Label(link.context.title, systemImage: link.context.symbol)
                            }
                            .buttonStyle(.link)
                            Spacer()
                            RoleBadge(role: link.role, language: model.language)
                        }
                    }
                } else {
                    Text(model.t(.notLinked))
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button(model.t(.linkToContexts)) { linking = true }
                Button(model.t(.addToSet)) { addingToSet = true }
            }

            Section(model.t(.features)) {
                FeatureAssignmentList(
                    model: model,
                    owner: .asset,
                    ownerID: asset.id,
                    allowsContents: asset.kind == .folder && !model.index.children(of: asset.id).isEmpty
                )
            }

            Section(model.t(.relationsSection)) {
                ForEach(relations) { relation in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(model.language.pick(en: relation.label, tr: relation.labelTR))
                                .foregroundStyle(.secondary)
                            Text(relation.otherName).lineLimit(1)
                            Spacer()
                            Button(model.t(.goToItem)) {
                                Task { await model.revealAsset(relation.otherID) }
                            }
                            .buttonStyle(.borderless)
                        }
                        if !relation.note.isEmpty {
                            Text(relation.note)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Button(model.t(.relateFiles)) { relating = true }
            }

            Section(model.t(.metadata)) {
                MetadataEditor(entries: detail?.metadata ?? [], language: model.language) { key, value in
                    Task {
                        await model.setMetadata(.asset, asset.id, key: key, value: value)
                        detail = await model.assetDetail(asset.id)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $relating) {
            RelateFileSheet(model: model, sourceID: asset.id)
        }
        .sheet(isPresented: $linking) {
            LinkAssetsSheet(model: model, assetIDs: [asset.id])
        }
        .sheet(isPresented: $addingToSet) {
            AddToCollectionSheet(model: model, assetIDs: [asset.id])
        }
        .task(id: contextState.revision) {
            detail = await model.assetDetail(asset.id)
            relations = await model.assetRelations(of: asset.id)
        }
    }
}

/// Lists key/value pairs. Adding an existing key replaces its value; `nil` removes it.
struct MetadataEditor: View {
    let entries: [MetadataEntry]
    var language: AppLanguage = .en
    let onSet: (String, String?) -> Void

    @State private var newKey = ""
    @State private var newValue = ""

    var body: some View {
        ForEach(entries) { entry in
            HStack {
                Text(entry.key)
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 90, alignment: .leading)
                Text(entry.value)
                    .textSelection(.enabled)
                Spacer()
                RemoveButton(help: "\(L10n.text(.remove, language)) \(entry.key)") {
                    onSet(entry.key, nil)
                }
            }
        }
        HStack {
            TextField(L10n.text(.key, language), text: $newKey)
            TextField(L10n.text(.value, language), text: $newValue)
                .onSubmit(add)
            Button(L10n.text(.add, language), action: add)
                .disabled(newKey.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func add() {
        guard !newKey.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        onSet(newKey, newValue)
        newKey = ""
        newValue = ""
    }
}

struct ArchiveStateLabel: View {
    let state: ArchiveState
    var language: AppLanguage = .en

    var body: some View {
        switch state {
        case .unlinked:
            Text("—").foregroundStyle(.secondary)
        case .active:
            Text(L10n.text(.active, language))
        case .archived:
            Label(L10n.text(.archived, language), systemImage: "archivebox")
                .foregroundStyle(.secondary)
        }
    }
}

private struct RoleBadge: View {
    let role: Role
    let language: AppLanguage

    var body: some View {
        Text(language.pick(en: role.name, tr: role.nameTR))
            .font(.caption)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.quaternary, in: Capsule())
            .help(L10n.text(role.archiveBehavior == .keep ? .keepsActiveHelp : .archivesHelp, language))
    }
}

private struct RemoveButton: View {
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "minus.circle")
        }
        .buttonStyle(.borderless)
        .help(help)
        .accessibilityLabel(help)
    }
}
