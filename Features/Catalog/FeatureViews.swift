import SwiftUI

// MARK: - Settings

struct FeaturesPane: View {
    @ObservedObject var model: AppModel
    @EnvironmentObject private var features: FeatureCatalog
    @State private var selection: String?
    @State private var newEnglish = ""
    @State private var newTurkish = ""

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                List(selection: $selection) {
                    ForEach(features.templates) { template in
                        Label(model.language.pick(en: template.name, tr: template.nameTR), systemImage: "square.grid.3x3")
                            .tag(template.id)
                    }
                }
                .nativeSelectionAppearance(selection: selection)
                .listStyle(.sidebar)
                VStack(spacing: 6) {
                    TranslationField(model: model, label: model.t(.newTemplate), english: $newEnglish, turkish: $newTurkish, showsLabel: false, onSubmit: add)
                    Button(model.t(.add), action: add)
                        .disabled(!model.language.hasText(en: newEnglish, tr: newTurkish))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(8)
            }
            .frame(minWidth: 200, maxWidth: 240)

            Group {
                if let id = selection, let template = features.templates.first(where: { $0.id == id }) {
                    TemplateEditor(model: model, template: template)
                        .id(template.id)
                } else {
                    ContentUnavailableView(model.t(.noTemplatesYet), systemImage: "square.grid.3x3",
                                           description: Text(model.t(.featuresHint)))
                }
            }
            .frame(minWidth: 400, maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func add() {
        let english = newEnglish
        let turkish = newTurkish
        Task {
            if let id = await model.features.create(en: english, tr: turkish) {
                selection = id
                newEnglish = ""
                newTurkish = ""
            }
        }
    }
}

private struct TemplateEditor: View {
    @ObservedObject var model: AppModel
    let template: FeatureTemplate
    @State private var english: String
    @State private var turkish: String
    @State private var fields: [FeatureField]
    @State private var uses: [FeatureUse] = []
    @State private var showingUses = false

    init(model: AppModel, template: FeatureTemplate) {
        self.model = model
        self.template = template
        _english = State(initialValue: template.name)
        _turkish = State(initialValue: template.nameTR)
        _fields = State(initialValue: template.fields)
    }

    var body: some View {
        Form {
            Section {
                TranslationField(model: model, label: model.t(.name), english: $english, turkish: $turkish, onSubmit: save)
                Button(model.t(.save), action: save)
            }
            Section {
                ForEach($fields) { $field in
                    FieldEditor(model: model, field: $field) {
                        fields.removeAll { $0.id == field.id }
                    }
                }
                Button(model.t(.addField)) {
                    guard fields.count < FeatureLimits.fields else { return }
                    fields.append(FeatureField(id: UUID().uuidString, title: "", type: .text))
                }
                .disabled(fields.count >= FeatureLimits.fields)
            } header: {
                Text(model.t(.field))
            } footer: {
                Text(model.t(.featuresHint))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Button(model.t(.deleteTemplate), role: .destructive) {
                    Task {
                        let found = await model.featureTemplateUses(template.id)
                        if found.isEmpty {
                            await model.features.delete(template.id)
                        } else {
                            uses = found
                            showingUses = true
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $showingUses) {
            FeatureUseSheet(model: model, uses: uses, onRemove: {
                Task {
                    await model.features.delete(template.id, removeUses: true)
                    showingUses = false
                }
            }, onKeep: { showingUses = false })
        }
    }

    private func save() {
        var updated = template
        updated.name = english
        updated.nameTR = turkish
        updated.fields = fields.filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty || !$0.titleTR.trimmingCharacters(in: .whitespaces).isEmpty }
        let unchanged = updated.name == template.name && updated.nameTR == template.nameTR && updated.fields == template.fields
        guard !unchanged else { return }
        Task { await model.features.save(updated) }
    }
}

private struct FieldEditor: View {
    @ObservedObject var model: AppModel
    @Binding var field: FeatureField
    let onDelete: () -> Void
    @State private var english: String
    @State private var turkish: String
    @State private var uses: [FeatureUse] = []
    @State private var showingUses = false

    init(model: AppModel, field: Binding<FeatureField>, onDelete: @escaping () -> Void) {
        self.model = model
        _field = field
        self.onDelete = onDelete
        _english = State(initialValue: field.wrappedValue.title)
        _turkish = State(initialValue: field.wrappedValue.titleTR)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TranslationField(model: model, label: model.t(.field), english: $english, turkish: $turkish, showsLabel: false, onSubmit: commitNames)
                Picker(model.t(.fieldType), selection: $field.type) {
                    Text(model.t(.typeText)).tag(FeatureFieldType.text)
                    Text(model.t(.typeNumber)).tag(FeatureFieldType.number)
                    Text(model.t(.typeDate)).tag(FeatureFieldType.date)
                    Text(model.t(.typeList)).tag(FeatureFieldType.list)
                    Text(model.t(.typeTable)).tag(FeatureFieldType.table)
                }
                .labelsHidden()
                .frame(width: 110)
                Toggle(model.t(.required), isOn: $field.isRequired)
                IconButton(symbol: "minus.circle", help: model.t(.deleteField), action: askDelete)
            }
            if field.type == .list {
                Toggle(model.t(.multiple), isOn: $field.allowsMultiple)
                OptionList(model: model, options: $field.options)
                Text(model.t(.listNeedsOption)).font(.caption).foregroundStyle(.secondary)
            }
            if field.type == .table {
                ColumnList(model: model, columns: $field.columns)
                Text(model.t(.tableNeedsColumn)).font(.caption).foregroundStyle(.secondary)
            }
        }
        .onChange(of: english) { commitNames() }
        .onChange(of: turkish) { commitNames() }
        .sheet(isPresented: $showingUses) {
            FeatureUseSheet(model: model, uses: uses, onRemove: {
                let id = field.id
                Task {
                    await model.features.deleteField(id)
                    onDelete()
                    showingUses = false
                }
            }, onKeep: { showingUses = false })
        }
    }

    private func askDelete() {
        let id = field.id
        Task {
            let found = await model.featureFieldUses(id)
            if found.isEmpty { onDelete() }
            else { uses = found; showingUses = true }
        }
    }

    private func commitNames() {
        field.title = english
        field.titleTR = turkish
    }
}

private struct OptionList: View {
    @ObservedObject var model: AppModel
    @Binding var options: [FeatureOption]
    @State private var english = ""
    @State private var turkish = ""

    var body: some View {
        ForEach(options) { option in
            HStack {
                Text(model.language.pick(en: option.label, tr: option.labelTR))
                Spacer()
                Button { options.removeAll { $0.id == option.id } } label: {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.borderless)
            }
        }
        HStack {
            TranslationField(model: model, label: model.t(.addOption), english: $english, turkish: $turkish, showsLabel: false)
            Button(model.t(.add)) {
                guard Bilingual.make(en: english, tr: turkish) != nil, options.count < FeatureLimits.options else { return }
                options.append(FeatureOption(id: UUID().uuidString, label: english, labelTR: turkish))
                english = ""
                turkish = ""
            }
            .disabled(!model.language.hasText(en: english, tr: turkish))
        }
    }
}

private struct ColumnList: View {
    @ObservedObject var model: AppModel
    @Binding var columns: [FeatureColumn]

    var body: some View {
        ForEach($columns) { $column in
            ColumnEditor(model: model, column: $column) {
                columns.removeAll { $0.id == column.id }
            }
        }
        Button(model.t(.addColumn)) {
            guard columns.count < FeatureLimits.columns else { return }
            columns.append(FeatureColumn(id: UUID().uuidString, title: "", type: .text))
        }
        .disabled(columns.count >= FeatureLimits.columns)
    }
}

private struct ColumnEditor: View {
    @ObservedObject var model: AppModel
    @Binding var column: FeatureColumn
    let onDelete: () -> Void
    @State private var english: String
    @State private var turkish: String

    init(model: AppModel, column: Binding<FeatureColumn>, onDelete: @escaping () -> Void) {
        self.model = model
        _column = column
        self.onDelete = onDelete
        _english = State(initialValue: column.wrappedValue.title)
        _turkish = State(initialValue: column.wrappedValue.titleTR)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(model.t(.columnName))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                IconButton(symbol: "minus.circle", help: model.t(.delete), action: onDelete)
            }
            TranslationField(model: model, label: model.t(.columnName), english: $english, turkish: $turkish, showsLabel: false)
            Picker(model.t(.fieldType), selection: $column.type) {
                Text(model.t(.typeText)).tag(FeatureFieldType.text)
                Text(model.t(.typeNumber)).tag(FeatureFieldType.number)
                Text(model.t(.typeDate)).tag(FeatureFieldType.date)
                Text(model.t(.typeList)).tag(FeatureFieldType.list)
            }
            if column.type == .list {
                Toggle(model.t(.multiple), isOn: $column.allowsMultiple)
                OptionList(model: model, options: $column.options)
            }
        }
        .padding(8)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.smallRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.smallRadius).strokeBorder(Theme.hairline))
        .onChange(of: english) { commit() }
        .onChange(of: turkish) { commit() }
    }

    private func commit() {
        column.title = english
        column.titleTR = turkish
    }
}

// MARK: - Selecting a template on an owner

struct FeatureAssignmentList: View {
    @ObservedObject var model: AppModel
    @EnvironmentObject private var features: FeatureCatalog
    let owner: FeatureOwner
    let ownerID: String
    /// A folder can pass its templates on to the items inside it.
    var allowsContents = false

    @State private var assignments: [FeatureAssignment] = []
    @State private var draft: [String: [String: String]] = [:]
    @State private var dirty = false
    @State private var templateToAdd: String?
    @State private var includeContents = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if features.templates.isEmpty {
                Text(model.t(.noFeatureTemplates))
                    .foregroundStyle(.secondary)
            }
            if allowsContents {
                Toggle(model.t(.includeDescendants), isOn: Binding(
                    get: { includeContents },
                    set: { on in
                        includeContents = on
                        let ids = on ? model.descendantIDs(of: ownerID) : []
                        let templates = assignments.map(\.templateID)
                        Task {
                            await model.features.setIncludesContents(on, owner: owner, ownerID: ownerID)
                            if on {
                                for template in templates {
                                    await model.features.spread(template, from: ownerID, to: ids)
                                }
                            }
                        }
                    }
                ))
                Text(model.t(.includeContentsHelp))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(assignments) { assignment in
                if let template = features.templates.first(where: { $0.id == assignment.templateID }) {
                    AssignmentCard(
                        model: model,
                        template: template,
                        values: binding(for: template.id),
                        onRemove: { remove(template.id) }
                    )
                    .id(template.fields.map(\.id).joined(separator: "|"))
                }
            }
            let available = features.templates.filter { template in !assignments.contains { $0.templateID == template.id } }
            HStack {
                Spacer()
                Button(model.t(.save)) { Task { await save() } }
                    .disabled(!dirty)
            }
            if !available.isEmpty {
                HStack {
                    Picker(model.t(.template), selection: $templateToAdd) {
                        Text(model.t(.choose)).tag(String?.none)
                        ForEach(available) { template in
                            Text(model.language.pick(en: template.name, tr: template.nameTR)).tag(Optional(template.id))
                        }
                    }
                    Button(model.t(.addTemplate)) {
                        guard let templateToAdd else { return }
                        let id = templateToAdd
                        let include = includeContents
                        self.templateToAdd = nil
                        Task {
                            await model.features.assign(id, to: owner, ownerID: ownerID, includesContents: include)
                            if include {
                                await model.features.spread(id, from: ownerID, to: model.descendantIDs(of: ownerID))
                            }
                        }
                    }
                    .disabled(templateToAdd == nil)
                }
            }
        }
        .task(id: "\(ownerID)|\(features.revision)") { await reload() }
    }

    private func binding(for templateID: String) -> Binding<[String: String]> {
        Binding(
            get: { draft[templateID] ?? [:] },
            set: {
                draft[templateID] = $0
                dirty = true
            }
        )
    }

    private func reload() async {
        let loaded = await model.features.assignments(owner, ownerID)
        guard !Task.isCancelled else { return }
        assignments = loaded
        if !loaded.isEmpty {
            includeContents = loaded.contains { $0.includesContents }
        }
        guard !dirty else { return }
        var next: [String: [String: String]] = [:]
        for assignment in loaded {
            var values = assignment.values
            if let template = features.templates.first(where: { $0.id == assignment.templateID }) {
                for field in template.fields where values[field.id] == nil {
                    values[field.id] = ""
                }
            }
            next[assignment.templateID] = values
        }
        draft = next
    }

    private func save() async {
        guard dirty else { return }
        dirty = false
        let include = includeContents
        let templates = assignments.map(\.templateID)
        for assignment in assignments {
            guard let values = draft[assignment.templateID] else { continue }
            await model.features.setValues(values, owner: owner, ownerID: ownerID, templateID: assignment.templateID)
        }
        if include {
            let ids = model.descendantIDs(of: ownerID)
            for template in templates {
                await model.features.spread(template, from: ownerID, to: ids)
            }
        }
    }

    private func remove(_ templateID: String) {
        Task { await model.features.unassign(templateID, from: owner, ownerID: ownerID) }
    }
}

struct FeatureSheet: View {
    @ObservedObject var model: AppModel
    let owner: FeatureOwner
    let ownerID: String
    let title: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            FeatureAssignmentList(model: model, owner: owner, ownerID: ownerID)
            HStack {
                Spacer()
                Button(model.t(.ok)) { dismiss() }
            }
        }
        .padding(16)
        .frame(minWidth: 460, minHeight: 320)
    }
}

private struct AssignmentCard: View {
    @ObservedObject var model: AppModel
    let template: FeatureTemplate
    @Binding var values: [String: String]
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(model.language.pick(en: template.name, tr: template.nameTR))
                    .font(.headline)
                Spacer()
                Button(role: .destructive, action: onRemove) {
                    Image(systemName: "minus.circle")
                }
                .buttonStyle(.borderless)
                .help(model.t(.remove))
            }
            ForEach(template.fields) { field in
                FieldValueEditor(model: model, field: field, text: Binding(
                    get: { values[field.id] ?? "" },
                    set: { values[field.id] = $0 }
                ))
            }
        }
        .padding(8)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct FieldValueEditor: View {
    @ObservedObject var model: AppModel
    let field: FeatureField
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(model.language.pick(en: field.title, tr: field.titleTR))
                if field.isRequired {
                    Text(model.t(.required)).font(.caption).foregroundStyle(.secondary)
                }
            }
            editor
        }
    }

    @ViewBuilder
    private var editor: some View {
        switch field.type {
        case .text:
            TextField(model.t(.typeText), text: $text, axis: .vertical)
                .textFieldStyle(.roundedBorder)
        case .number:
            TextField(model.t(.typeNumber), text: Binding(
                get: { text },
                set: { text = FeatureValues.filteredNumber($0) }
            ))
            .textFieldStyle(.roundedBorder)
        case .date:
            if let date = FeatureValues.day(text) {
                HStack {
                    DatePicker(model.t(.typeDate), selection: Binding(
                        get: { date },
                        set: { text = FeatureValues.dayString($0) }
                    ), displayedComponents: .date)
                    .labelsHidden()
                    Button(model.t(.clearValue)) { text = "" }
                        .buttonStyle(.borderless)
                }
            } else {
                Button(model.t(.setDate)) { text = FeatureValues.dayString(Date()) }
            }
        case .list:
            let selected = Set(FeatureValues.listIDs(text))
            if field.allowsMultiple {
                ForEach(field.options) { option in
                    Toggle(model.language.pick(en: option.label, tr: option.labelTR), isOn: Binding(
                        get: { selected.contains(option.id) },
                        set: { on in
                            var ids = selected
                            if on { ids.insert(option.id) } else { ids.remove(option.id) }
                            text = ids.joined(separator: "\n")
                        }
                    ))
                }
            } else {
                Picker(model.language.pick(en: field.title, tr: field.titleTR), selection: Binding(
                    get: { selected.first },
                    set: { text = $0 ?? "" }
                )) {
                    Text(model.t(.choose)).tag(String?.none)
                    ForEach(field.options) { option in
                        Text(model.language.pick(en: option.label, tr: option.labelTR)).tag(Optional(option.id))
                    }
                }
                .labelsHidden()
            }
        case .table:
            TableValueEditor(model: model, field: field, text: $text)
        }
    }
}

private struct TableValueEditor: View {
    @ObservedObject var model: AppModel
    let field: FeatureField
    @Binding var text: String

    private var rows: [[String: String]] { FeatureValues.tableRows(text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !field.columns.isEmpty {
                HStack(spacing: 6) {
                    ForEach(field.columns) { column in
                        Text(model.language.pick(en: column.title, tr: column.titleTR))
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Color.clear.frame(width: 16)
                }
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                HStack(spacing: 6) {
                    ForEach(field.columns) { column in
                        tableCell(column: column, row: row, index: index)
                    }
                    Button { remove(index) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                }
            }
            Button(model.t(.addRow)) {
                guard rows.count < FeatureLimits.rows else { return }
                write(rows + [[:]])
            }
            .disabled(rows.count >= FeatureLimits.rows)
        }
    }

    @ViewBuilder
    private func tableCell(column: FeatureColumn, row: [String: String], index: Int) -> some View {
        let value = row[column.id] ?? ""
        switch column.type {
        case .number:
            TextField(model.t(.typeNumber), text: Binding(
                get: { value },
                set: { update(row: index, column: column.id, value: FeatureValues.filteredNumber($0)) }
            ))
            .textFieldStyle(.roundedBorder)
        case .date:
            if let date = FeatureValues.day(value) {
                DatePicker(model.t(.typeDate), selection: Binding(
                    get: { date },
                    set: { update(row: index, column: column.id, value: FeatureValues.dayString($0)) }
                ), displayedComponents: .date)
                .labelsHidden()
            } else {
                Button(model.t(.setDate)) {
                    update(row: index, column: column.id, value: FeatureValues.dayString(Date()))
                }
            }
        case .list:
            Picker(model.t(.choose), selection: Binding(
                get: { value.isEmpty ? nil : value },
                set: { update(row: index, column: column.id, value: $0 ?? "") }
            )) {
                Text(model.t(.choose)).tag(String?.none)
                ForEach(column.options) { option in
                    Text(model.language.pick(en: option.label, tr: option.labelTR)).tag(Optional(option.id))
                }
            }
            .labelsHidden()
        default:
            TextField("", text: Binding(
                get: { value },
                set: { update(row: index, column: column.id, value: $0) }
            ))
            .textFieldStyle(.roundedBorder)
        }
    }

    private func update(row index: Int, column: String, value: String) {
        var next = rows
        guard next.indices.contains(index) else { return }
        next[index][column] = value
        write(next)
    }

    private func remove(_ index: Int) {
        var next = rows
        guard next.indices.contains(index) else { return }
        next.remove(at: index)
        write(next)
    }

    private func write(_ rows: [[String: String]]) {
        guard let data = try? JSONSerialization.data(withJSONObject: rows),
              let encoded = String(data: data, encoding: .utf8) else { return }
        text = encoded == "[]" ? "" : encoded
    }
}

private struct FeatureUseSheet: View {
    @ObservedObject var model: AppModel
    let uses: [FeatureUse]
    let onRemove: () -> Void
    let onKeep: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(String(format: model.t(.featureUsedTitle), uses.count))
                .font(.headline)
            Text(model.t(.featureUsedMessage))
                .foregroundStyle(.secondary)
            List(uses) { use in
                VStack(alignment: .leading, spacing: 2) {
                    Text(ownerTitle(use.owner))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(use.name).lineLimit(1)
                    if !use.value.isEmpty {
                        Text(use.value)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }
            .frame(minHeight: 180)
            HStack {
                Button(model.t(.keepAsIs), action: onKeep)
                Spacer()
                Button(model.t(.removeFromAll), role: .destructive, action: onRemove)
            }
        }
        .padding(16)
        .frame(width: 440, height: 420)
    }

    private func ownerTitle(_ owner: String) -> String {
        switch owner {
        case FeatureOwner.asset.rawValue: return model.t(.assets)
        case FeatureOwner.context.rawValue: return model.t(.context)
        case FeatureOwner.kind.rawValue: return model.t(.kind)
        case FeatureOwner.status.rawValue: return model.t(.status)
        case FeatureOwner.role.rawValue: return model.t(.role)
        case FeatureOwner.relation.rawValue: return model.t(.relation)
        default: return owner
        }
    }
}
