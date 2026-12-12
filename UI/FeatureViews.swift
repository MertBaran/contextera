import SwiftUI

// MARK: - Settings

struct FeaturesPane: View {
    @ObservedObject var model: AppModel
    @State private var selection: String?
    @State private var newPrimary = ""
    @State private var newOther = ""

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                List(selection: $selection) {
                    ForEach(model.features.templates) { template in
                        Label(model.language.pick(en: template.name, tr: template.nameTR), systemImage: "square.grid.3x3")
                            .tag(template.id)
                    }
                }
                .listStyle(.sidebar)
                VStack(spacing: 6) {
                    NamePair(model: model, primary: $newPrimary, other: $newOther, primaryLabel: model.t(.newTemplate), onSubmit: add)
                    Button(model.t(.add), action: add)
                        .disabled(newPrimary.trimmingCharacters(in: .whitespaces).isEmpty)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(8)
            }
            .frame(minWidth: 200, maxWidth: 240)

            Group {
                if let id = selection, let template = model.features.templates.first(where: { $0.id == id }) {
                    TemplateEditor(model: model, template: template)
                        .id("\(template.id)|\(model.language.rawValue)")
                } else {
                    ContentUnavailableView(model.t(.noTemplatesYet), systemImage: "square.grid.3x3",
                                           description: Text(model.t(.featuresHint)))
                }
            }
            .frame(minWidth: 400, maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func add() {
        let pair = NamePair.stored(primary: newPrimary, other: newOther, language: model.language)
        Task {
            if let id = await model.features.create(en: pair.en, tr: pair.tr) {
                selection = id
                newPrimary = ""
                newOther = ""
            }
        }
    }
}

private struct TemplateEditor: View {
    @ObservedObject var model: AppModel
    let template: FeatureTemplate
    @State private var primary: String
    @State private var other: String
    @State private var fields: [FeatureField]

    init(model: AppModel, template: FeatureTemplate) {
        self.model = model
        self.template = template
        let names = NamePair.fields(en: template.name, tr: template.nameTR, language: model.language)
        _primary = State(initialValue: names.primary)
        _other = State(initialValue: names.other)
        _fields = State(initialValue: template.fields)
    }

    var body: some View {
        Form {
            Section {
                NamePair(model: model, primary: $primary, other: $other, primaryLabel: model.t(.name), onSubmit: save)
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
                    Task { await model.features.delete(template.id) }
                }
            }
        }
        .formStyle(.grouped)
        .onDisappear(perform: save)
    }

    private func save() {
        let names = NamePair.stored(primary: primary, other: other, language: model.language)
        var updated = template
        updated.name = names.en
        updated.nameTR = names.tr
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
    @State private var primary: String
    @State private var other: String

    init(model: AppModel, field: Binding<FeatureField>, onDelete: @escaping () -> Void) {
        self.model = model
        _field = field
        self.onDelete = onDelete
        let names = NamePair.fields(en: field.wrappedValue.title, tr: field.wrappedValue.titleTR, language: model.language)
        _primary = State(initialValue: names.primary)
        _other = State(initialValue: names.other)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField(model.t(.field), text: $primary)
                    .onSubmit(commitNames)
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
                IconButton(symbol: "minus.circle", help: model.t(.deleteField), action: onDelete)
            }
            TextField(NamePair.otherName(model.language), text: $other)
                .font(.caption)
                .help(model.t(.sameIfEmpty))
                .onSubmit(commitNames)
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
        .onChange(of: primary) { commitNames() }
        .onChange(of: other) { commitNames() }
    }

    private func commitNames() {
        let names = NamePair.stored(primary: primary, other: other, language: model.language)
        field.title = names.en
        field.titleTR = names.tr
    }
}

private struct OptionList: View {
    @ObservedObject var model: AppModel
    @Binding var options: [FeatureOption]
    @State private var primary = ""
    @State private var other = ""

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
            TextField(model.t(.addOption), text: $primary)
            TextField(NamePair.otherName(model.language), text: $other)
            Button(model.t(.add)) {
                let names = NamePair.stored(primary: primary, other: other, language: model.language)
                guard Bilingual.make(en: names.en, tr: names.tr) != nil, options.count < FeatureLimits.options else { return }
                options.append(FeatureOption(id: UUID().uuidString, label: names.en, labelTR: names.tr))
                primary = ""
                other = ""
            }
            .disabled(primary.trimmingCharacters(in: .whitespaces).isEmpty)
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
    @State private var primary: String
    @State private var other: String

    init(model: AppModel, column: Binding<FeatureColumn>, onDelete: @escaping () -> Void) {
        self.model = model
        _column = column
        self.onDelete = onDelete
        let names = NamePair.fields(en: column.wrappedValue.title, tr: column.wrappedValue.titleTR, language: model.language)
        _primary = State(initialValue: names.primary)
        _other = State(initialValue: names.other)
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
            TextField(model.t(.columnName), text: $primary)
                .textFieldStyle(.roundedBorder)
            TextField(NamePair.otherName(model.language), text: $other)
                .textFieldStyle(.roundedBorder)
                .help(model.t(.sameIfEmpty))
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
        .onChange(of: primary) { commit() }
        .onChange(of: other) { commit() }
    }

    private func commit() {
        let names = NamePair.stored(primary: primary, other: other, language: model.language)
        column.title = names.en
        column.titleTR = names.tr
    }
}

// MARK: - Selecting a template on an owner

struct FeatureAssignmentList: View {
    @ObservedObject var model: AppModel
    let owner: FeatureOwner
    let ownerID: String
    /// Other owners that receive the same assignment and values, such as the contents of a folder.
    var spreadIDs: [String] = []

    @State private var assignments: [FeatureAssignment] = []
    @State private var draft: [String: [String: String]] = [:]
    @State private var dirty = false
    @State private var templateToAdd: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.features.templates.isEmpty {
                Text(model.t(.noFeatureTemplates))
                    .foregroundStyle(.secondary)
            }
            ForEach(assignments) { assignment in
                if let template = model.features.templates.first(where: { $0.id == assignment.templateID }) {
                    AssignmentCard(
                        model: model,
                        template: template,
                        values: binding(for: template.id),
                        onRemove: { remove(template.id) }
                    )
                }
            }
            let available = model.features.templates.filter { template in !assignments.contains { $0.templateID == template.id } }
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
                        self.templateToAdd = nil
                        Task {
                            await save()
                            await model.features.assign(id, to: owner, ownerID: ownerID)
                            for extra in spreadIDs {
                                await model.features.assign(id, to: owner, ownerID: extra)
                            }
                        }
                    }
                    .disabled(templateToAdd == nil)
                }
            }
        }
        .task(id: "\(ownerID)|\(model.featureRevision)") { await reload() }
        .onDisappear { Task { await save() } }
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
        assignments = loaded
        guard !dirty else { return }
        var next: [String: [String: String]] = [:]
        for assignment in loaded { next[assignment.templateID] = assignment.values }
        draft = next
    }

    private func save() async {
        guard dirty else { return }
        dirty = false
        for assignment in assignments {
            guard let values = draft[assignment.templateID] else { continue }
            await model.features.setValues(values, owner: owner, ownerID: ownerID, templateID: assignment.templateID)
            for extra in spreadIDs {
                await model.features.setValues(values, owner: owner, ownerID: extra, templateID: assignment.templateID)
            }
        }
    }

    private func remove(_ templateID: String) {
        Task {
            await save()
            await model.features.unassign(templateID, from: owner, ownerID: ownerID)
        }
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
            TextField(model.t(.typeNumber), text: $text)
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
                        TextField("", text: Binding(
                            get: { row[column.id] ?? "" },
                            set: { update(row: index, column: column.id, value: $0) }
                        ))
                        .textFieldStyle(.roundedBorder)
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
