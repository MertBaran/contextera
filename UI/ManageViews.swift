import SwiftUI

/// App-wide management of kinds, statuses, roles and relation types. Shown in the Settings window.
struct ManageView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        TabView {
            KindsPane(model: model)
                .tabItem { Label(model.t(.kinds), systemImage: "square.stack.3d.up") }
            RolesPane(model: model)
                .tabItem { Label(model.t(.roles), systemImage: "person.crop.rectangle.stack") }
            RelationTypesPane(model: model)
                .tabItem { Label(model.t(.relations), systemImage: "arrow.left.arrow.right") }
            FeaturesPane(model: model)
                .tabItem { Label(model.t(.features), systemImage: "square.grid.3x3") }
        }
        .frame(width: 860, height: 640)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Text(model.t(.language))
                    .foregroundStyle(.secondary)
                LanguagePicker(model: model)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .alert(model.t(.somethingWentWrong), isPresented: Binding(
            get: { model.actionError != nil },
            set: { if !$0 { model.actionError = nil } }
        )) {
            Button(model.t(.ok)) {}
        } message: {
            Text(model.say(model.actionError ?? ""))
        }
        .task { await model.loadContexts() }
    }
}

struct LanguagePicker: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Picker(model.t(.language), selection: Binding(
            get: { model.language },
            set: { model.setLanguage($0) }
        )) {
            Text(model.t(.turkish)).tag(AppLanguage.tr)
            Text(model.t(.english)).tag(AppLanguage.en)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 180)
    }
}

// MARK: - Two languages

/// The language the user is working in, then the other one. An empty other side copies the filled side on save.
struct NamePair: View {
    @ObservedObject var model: AppModel
    @Binding var primary: String
    @Binding var other: String
    var primaryLabel: String
    var onSubmit: () -> Void = {}

    var body: some View {
        TextField(primaryLabel, text: $primary)
            .onSubmit(onSubmit)
        TextField(NamePair.otherName(model.language), text: $other)
            .onSubmit(onSubmit)
            .help(model.t(.sameIfEmpty))
    }

    static func otherName(_ language: AppLanguage) -> String {
        language == .tr ? "English" : "Türkçe"
    }

    static func stored(primary: String, other: String, language: AppLanguage) -> (en: String, tr: String) {
        language == .tr ? (other, primary) : (primary, other)
    }

    static func fields(en: String, tr: String, language: AppLanguage) -> (primary: String, other: String) {
        switch language {
        case .tr: return (tr.isEmpty ? en : tr, en == tr ? "" : en)
        case .en: return (en.isEmpty ? tr : en, en == tr ? "" : tr)
        }
    }
}

// MARK: - Kinds

private struct KindsPane: View {
    @ObservedObject var model: AppModel
    @State private var selection: String?
    @State private var newPrimary = ""
    @State private var newOther = ""

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                List(selection: $selection) {
                    ForEach(model.kinds) { kind in
                        Label(model.language.pick(en: kind.name, tr: kind.nameTR), systemImage: SymbolField.valid(kind.symbol) ? kind.symbol : "circle")
                            .tag(kind.id)
                    }
                }
                VStack(spacing: 6) {
                    NamePair(model: model, primary: $newPrimary, other: $newOther, primaryLabel: model.t(.newKind), onSubmit: add)
                    Button(model.t(.add), action: add)
                        .disabled(newPrimary.trimmingCharacters(in: .whitespaces).isEmpty)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(8)
            }
            .frame(minWidth: 220, maxWidth: 260)

            Group {
                if let id = selection, let kind = model.kind(id) {
                    KindEditor(model: model, kind: kind)
                        .id("\(kind.id)|\(model.language.rawValue)")
                } else {
                    ContentUnavailableView(model.t(.selectKind), systemImage: "square.stack.3d.up",
                                           description: Text(model.t(.selectKindDetail)))
                }
            }
            .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            if selection == nil { selection = model.kinds.first?.id }
        }
    }

    private func add() {
        let pair = NamePair.stored(primary: newPrimary, other: newOther, language: model.language)
        Task {
            if let id = await model.createKind(en: pair.en, tr: pair.tr, symbol: "circle") {
                selection = id
                newPrimary = ""
                newOther = ""
            }
        }
    }
}

private struct KindEditor: View {
    @ObservedObject var model: AppModel
    let kind: ContextKind

    @State private var primary: String
    @State private var other: String
    @State private var symbol: String
    @State private var newPrimary = ""
    @State private var newOther = ""
    @State private var newStatusClosed = false

    init(model: AppModel, kind: ContextKind) {
        self.model = model
        self.kind = kind
        let fields = NamePair.fields(en: kind.name, tr: kind.nameTR, language: model.language)
        _primary = State(initialValue: fields.primary)
        _other = State(initialValue: fields.other)
        _symbol = State(initialValue: kind.symbol)
    }

    var body: some View {
        Form {
            Section {
                NamePair(model: model, primary: $primary, other: $other, primaryLabel: model.t(.name), onSubmit: save)
                SymbolField(model: model, symbol: $symbol, onSubmit: save)
                Button(model.t(.save), action: save)
            }

            Section {
                ForEach(Array(kind.statuses.enumerated()), id: \.element.id) { index, status in
                    StatusRow(
                        model: model,
                        status: status,
                        isInitial: index == 0,
                        canMoveUp: index > 0,
                        canMoveDown: index < kind.statuses.count - 1
                    )
                    .id("\(status.id)|\(status.name)|\(status.nameTR)|\(status.isClosed)|\(model.language.rawValue)")
                }
                VStack(alignment: .leading, spacing: 6) {
                    NamePair(model: model, primary: $newPrimary, other: $newOther, primaryLabel: model.t(.newStatus), onSubmit: addStatus)
                    HStack {
                        Toggle(model.t(.closed), isOn: $newStatusClosed)
                        Spacer()
                        Button(model.t(.add), action: addStatus)
                            .disabled(newPrimary.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            } header: {
                Text(model.t(.statuses))
            } footer: {
                Text(model.t(.statusesFooter))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(model.t(.features)) {
                FeatureAssignmentList(model: model, owner: .kind, ownerID: kind.id)
            }

            Section {
                Button(model.t(.deleteKind), role: .destructive) {
                    Task { await model.deleteKind(kind) }
                }
            } footer: {
                Text(model.t(.deleteKindFooter))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onDisappear(perform: save)
    }

    private func save() {
        let pair = NamePair.stored(primary: primary, other: other, language: model.language)
        guard let names = Bilingual.make(en: pair.en, tr: pair.tr) else { return }
        guard names.en != kind.name || names.tr != kind.nameTR || symbol != kind.symbol else { return }
        var updated = kind
        updated.name = names.en
        updated.nameTR = names.tr
        updated.symbol = symbol
        Task { await model.updateKind(updated) }
    }

    private func addStatus() {
        let pair = NamePair.stored(primary: newPrimary, other: newOther, language: model.language)
        let closed = newStatusClosed
        newPrimary = ""
        newOther = ""
        newStatusClosed = false
        Task { await model.addStatus(to: kind, en: pair.en, tr: pair.tr, isClosed: closed) }
    }
}

private struct StatusRow: View {
    @ObservedObject var model: AppModel
    let status: ContextStatus
    let isInitial: Bool
    let canMoveUp: Bool
    let canMoveDown: Bool

    @State private var primary: String
    @State private var other: String
    @State private var showingFeatures = false

    init(model: AppModel, status: ContextStatus, isInitial: Bool, canMoveUp: Bool, canMoveDown: Bool) {
        self.model = model
        self.status = status
        self.isInitial = isInitial
        self.canMoveUp = canMoveUp
        self.canMoveDown = canMoveDown
        let fields = NamePair.fields(en: status.name, tr: status.nameTR, language: model.language)
        _primary = State(initialValue: fields.primary)
        _other = State(initialValue: fields.other)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                TextField(model.t(.status), text: $primary)
                    .labelsHidden()
                    .onSubmit(save)
                if isInitial {
                    Text(model.t(.initial))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Toggle(model.t(.closed), isOn: Binding(
                    get: { status.isClosed },
                    set: { closed in
                        var updated = status
                        updated.isClosed = closed
                        Task { await model.updateStatus(updated) }
                    }
                ))
                IconButton(symbol: "chevron.up", help: model.t(.moveUp)) {
                    Task { await model.moveStatus(status, by: -1) }
                }
                .disabled(!canMoveUp)
                IconButton(symbol: "chevron.down", help: model.t(.moveDown)) {
                    Task { await model.moveStatus(status, by: 1) }
                }
                .disabled(!canMoveDown)
                IconButton(symbol: "square.grid.3x3", help: model.t(.features)) {
                    showingFeatures = true
                }
                IconButton(symbol: "minus.circle", help: model.t(.deleteStatus)) {
                    Task { await model.deleteStatus(status) }
                }
                IconButton(symbol: "checkmark", help: model.t(.save), action: save)
            }
            TextField(NamePair.otherName(model.language), text: $other)
                .font(.caption)
                .onSubmit(save)
        }
        .onDisappear(perform: save)
        .sheet(isPresented: $showingFeatures) {
            FeatureSheet(
                model: model, owner: .status, ownerID: status.id,
                title: model.language.pick(en: status.name, tr: status.nameTR)
            )
        }
    }

    private func save() {
        let pair = NamePair.stored(primary: primary, other: other, language: model.language)
        guard let names = Bilingual.make(en: pair.en, tr: pair.tr) else { return }
        guard names.en != status.name || names.tr != status.nameTR else { return }
        var updated = status
        updated.name = names.en
        updated.nameTR = names.tr
        Task { await model.updateStatus(updated) }
    }
}

/// SF Symbol name entry with a live preview.
private struct SymbolField: View {
    @ObservedObject var model: AppModel
    @Binding var symbol: String
    let onSubmit: () -> Void

    static func valid(_ name: String) -> Bool {
        NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
    }

    var body: some View {
        HStack {
            TextField(model.t(.symbol), text: $symbol, prompt: Text(model.t(.symbolPrompt)))
                .onSubmit(onSubmit)
            if Self.valid(symbol) {
                Image(systemName: symbol)
                    .frame(width: 24)
            } else {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .help(model.t(.unknownSymbol))
                    .frame(width: 24)
            }
        }
    }
}

// MARK: - Roles

private struct RolesPane: View {
    @ObservedObject var model: AppModel
    @State private var newPrimary = ""
    @State private var newOther = ""
    @State private var newBehavior: ArchiveBehavior = .follow

    var body: some View {
        Form {
            Section {
                ForEach(model.roles) { role in
                    RoleRow(model: model, role: role)
                        .id("\(role.id)|\(role.name)|\(role.nameTR)|\(role.archiveBehavior.rawValue)|\(model.language.rawValue)")
                }
                VStack(alignment: .leading, spacing: 6) {
                    NamePair(model: model, primary: $newPrimary, other: $newOther, primaryLabel: model.t(.newRole), onSubmit: add)
                    HStack {
                        BehaviorPicker(model: model, behavior: $newBehavior)
                        Spacer()
                        Button(model.t(.add), action: add)
                            .disabled(newPrimary.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            } footer: {
                Text(model.t(.rolesFooter))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func add() {
        let pair = NamePair.stored(primary: newPrimary, other: newOther, language: model.language)
        let behavior = newBehavior
        newPrimary = ""
        newOther = ""
        Task { await model.createRole(en: pair.en, tr: pair.tr, archiveBehavior: behavior) }
    }
}

private struct RoleRow: View {
    @ObservedObject var model: AppModel
    let role: Role
    @State private var primary: String
    @State private var other: String
    @State private var showingFeatures = false

    init(model: AppModel, role: Role) {
        self.model = model
        self.role = role
        let fields = NamePair.fields(en: role.name, tr: role.nameTR, language: model.language)
        _primary = State(initialValue: fields.primary)
        _other = State(initialValue: fields.other)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                TextField(model.t(.role), text: $primary)
                    .labelsHidden()
                    .onSubmit(save)
                BehaviorPicker(model: model, behavior: Binding(
                    get: { role.archiveBehavior },
                    set: { behavior in
                        var updated = role
                        updated.archiveBehavior = behavior
                        Task { await model.updateRole(updated) }
                    }
                ))
                IconButton(symbol: "square.grid.3x3", help: model.t(.features)) {
                    showingFeatures = true
                }
                IconButton(symbol: "minus.circle", help: model.t(.deleteRole)) {
                    Task { await model.deleteRole(role) }
                }
                IconButton(symbol: "checkmark", help: model.t(.save), action: save)
            }
            TextField(NamePair.otherName(model.language), text: $other)
                .font(.caption)
                .onSubmit(save)
        }
        .onDisappear(perform: save)
        .sheet(isPresented: $showingFeatures) {
            FeatureSheet(model: model, owner: .role, ownerID: role.id, title: model.language.pick(en: role.name, tr: role.nameTR))
        }
    }

    private func save() {
        let pair = NamePair.stored(primary: primary, other: other, language: model.language)
        guard let names = Bilingual.make(en: pair.en, tr: pair.tr) else { return }
        guard names.en != role.name || names.tr != role.nameTR else { return }
        var updated = role
        updated.name = names.en
        updated.nameTR = names.tr
        Task { await model.updateRole(updated) }
    }
}

private struct BehaviorPicker: View {
    @ObservedObject var model: AppModel
    @Binding var behavior: ArchiveBehavior

    var body: some View {
        Picker(model.t(.whenCloses), selection: $behavior) {
            Text(model.t(.archive)).tag(ArchiveBehavior.follow)
            Text(model.t(.keepActiveShort)).tag(ArchiveBehavior.keep)
        }
        .labelsHidden()
        .fixedSize()
        .help(model.t(.behaviorHelp))
    }
}

// MARK: - Relation types

private struct RelationTypesPane: View {
    @ObservedObject var model: AppModel
    @State private var newPrimary = ""
    @State private var newOther = ""
    @State private var newInversePrimary = ""
    @State private var newInverseOther = ""

    var body: some View {
        Form {
            Section {
                ForEach(model.relationTypes) { type in
                    RelationTypeRow(model: model, type: type)
                        .id("\(type.id)|\(type.label)|\(type.labelTR)|\(type.inverseLabel)|\(type.inverseLabelTR)|\(model.language.rawValue)")
                }
                VStack(alignment: .leading, spacing: 6) {
                    NamePair(model: model, primary: $newPrimary, other: $newOther, primaryLabel: model.t(.label), onSubmit: add)
                    NamePair(model: model, primary: $newInversePrimary, other: $newInverseOther, primaryLabel: model.t(.inverse), onSubmit: add)
                    Button(model.t(.add), action: add)
                        .disabled(newPrimary.trimmingCharacters(in: .whitespaces).isEmpty)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            } footer: {
                Text(model.t(.relationFooter))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func add() {
        let label = NamePair.stored(primary: newPrimary, other: newOther, language: model.language)
        let inverse = NamePair.stored(primary: newInversePrimary, other: newInverseOther, language: model.language)
        newPrimary = ""
        newOther = ""
        newInversePrimary = ""
        newInverseOther = ""
        Task {
            await model.createRelationType(
                label: label.en, labelTR: label.tr, inverse: inverse.en, inverseTR: inverse.tr
            )
        }
    }
}

private struct RelationTypeRow: View {
    @ObservedObject var model: AppModel
    let type: RelationType
    @State private var primary: String
    @State private var other: String
    @State private var inversePrimary: String
    @State private var inverseOther: String
    @State private var showingFeatures = false

    init(model: AppModel, type: RelationType) {
        self.model = model
        self.type = type
        let label = NamePair.fields(en: type.label, tr: type.labelTR, language: model.language)
        let inverse = NamePair.fields(en: type.inverseLabel, tr: type.inverseLabelTR, language: model.language)
        _primary = State(initialValue: label.primary)
        _other = State(initialValue: label.other)
        _inversePrimary = State(initialValue: inverse.primary)
        _inverseOther = State(initialValue: inverse.other)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                TextField(model.t(.label), text: $primary)
                    .onSubmit(save)
                Image(systemName: "arrow.left.arrow.right")
                    .foregroundStyle(.secondary)
                TextField(model.t(.inverse), text: $inversePrimary)
                    .onSubmit(save)
                IconButton(symbol: "square.grid.3x3", help: model.t(.features)) {
                    showingFeatures = true
                }
                IconButton(symbol: "minus.circle", help: model.t(.deleteRelation)) {
                    Task { await model.deleteRelationType(type) }
                }
                IconButton(symbol: "checkmark", help: model.t(.save), action: save)
            }
            HStack {
                TextField(NamePair.otherName(model.language), text: $other)
                    .font(.caption)
                    .onSubmit(save)
                TextField(NamePair.otherName(model.language), text: $inverseOther)
                    .font(.caption)
                    .onSubmit(save)
            }
        }
        .onDisappear(perform: save)
        .sheet(isPresented: $showingFeatures) {
            FeatureSheet(
                model: model, owner: .relation, ownerID: type.id,
                title: model.language.pick(en: type.label, tr: type.labelTR)
            )
        }
    }

    private func save() {
        let label = NamePair.stored(primary: primary, other: other, language: model.language)
        let inverse = NamePair.stored(primary: inversePrimary, other: inverseOther, language: model.language)
        guard let labels = Bilingual.make(en: label.en, tr: label.tr),
              let inverses = Bilingual.make(en: inverse.en, tr: inverse.tr) else { return }
        guard labels.en != type.label || labels.tr != type.labelTR
                || inverses.en != type.inverseLabel || inverses.tr != type.inverseLabelTR else { return }
        var updated = type
        updated.label = labels.en
        updated.labelTR = labels.tr
        updated.inverseLabel = inverses.en
        updated.inverseLabelTR = inverses.tr
        Task { await model.updateRelationType(updated) }
    }
}

// MARK: - Shared

struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(.borderless)
        .help(help)
        .accessibilityLabel(help)
    }
}
