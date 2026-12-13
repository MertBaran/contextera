import Foundation

extension AssetStore {
    func featureTemplates() throws -> [FeatureTemplate] {
        let optionRows = try query("""
            SELECT id, field_id, column_id, label, label_tr, position
            FROM feature_option ORDER BY position, label
            """) { stmt -> (FeatureOption, String?, String?) in
            (
                FeatureOption(id: Self.text(stmt, 0) ?? "", label: Self.text(stmt, 3) ?? "", labelTR: Self.text(stmt, 4) ?? ""),
                Self.text(stmt, 1),
                Self.text(stmt, 2)
            )
        }
        var optionsByField: [String: [FeatureOption]] = [:]
        var optionsByColumn: [String: [FeatureOption]] = [:]
        for (option, fieldID, columnID) in optionRows {
            if let fieldID { optionsByField[fieldID, default: []].append(option) }
            if let columnID { optionsByColumn[columnID, default: []].append(option) }
        }
        let columnRows = try query("""
            SELECT id, field_id, type, title, title_tr, list_multiple, position
            FROM feature_column ORDER BY position, title
            """) { stmt -> (FeatureColumn, String) in
            let id = Self.text(stmt, 0) ?? ""
            let column = FeatureColumn(
                id: id,
                title: Self.text(stmt, 3) ?? "",
                titleTR: Self.text(stmt, 4) ?? "",
                type: FeatureFieldType(rawValue: Self.text(stmt, 2) ?? "") ?? .text,
                allowsMultiple: Self.int(stmt, 5) != 0,
                options: optionsByColumn[id] ?? []
            )
            return (column, Self.text(stmt, 1) ?? "")
        }
        var columnsByField: [String: [FeatureColumn]] = [:]
        for (column, fieldID) in columnRows {
            columnsByField[fieldID, default: []].append(column)
        }
        let fieldRows = try query("""
            SELECT id, template_id, type, title, title_tr, required, list_multiple, default_text, position
            FROM feature_field ORDER BY position, title
            """) { stmt -> (FeatureField, String) in
            let id = Self.text(stmt, 0) ?? ""
            let field = FeatureField(
                id: id,
                title: Self.text(stmt, 3) ?? "",
                titleTR: Self.text(stmt, 4) ?? "",
                type: FeatureFieldType(rawValue: Self.text(stmt, 2) ?? "") ?? .text,
                isRequired: Self.int(stmt, 5) != 0,
                allowsMultiple: Self.int(stmt, 6) != 0,
                options: optionsByField[id] ?? [],
                columns: columnsByField[id] ?? [],
                defaultText: Self.text(stmt, 7) ?? ""
            )
            return (field, Self.text(stmt, 1) ?? "")
        }
        var fieldsByTemplate: [String: [FeatureField]] = [:]
        for (field, templateID) in fieldRows {
            fieldsByTemplate[templateID, default: []].append(field)
        }
        return try query("SELECT id, name, name_tr FROM feature_template ORDER BY position, name") { stmt in
            let id = Self.text(stmt, 0) ?? ""
            return FeatureTemplate(id: id, name: Self.text(stmt, 1) ?? "", nameTR: Self.text(stmt, 2) ?? "", fields: fieldsByTemplate[id] ?? [])
        }
    }

    func createFeatureTemplate(name: String, nameTR: String = "") throws -> String {
        guard let names = Bilingual.make(en: name, tr: nameTR) else {
            throw AssetStoreError.rejected("emptyName")
        }
        let existing = try count("SELECT COUNT(*) FROM feature_template")
        guard existing < FeatureLimits.templates else { throw AssetStoreError.rejected("tooManyTemplates") }
        let id = UUID().uuidString
        let position = try count("SELECT COALESCE(MAX(position) + 1, 0) FROM feature_template")
        try execute(
            "INSERT INTO feature_template(id, name, name_tr, position) VALUES(?, ?, ?, ?)",
            id, names.en, names.tr, position
        )
        return id
    }

    /// Rewrites the template's fields. Field ids that disappear lose their stored values.
    func saveFeatureTemplate(_ template: FeatureTemplate) throws {
        guard let names = Bilingual.make(en: template.name, tr: template.nameTR) else {
            throw AssetStoreError.rejected("emptyName")
        }
        guard template.fields.count <= FeatureLimits.fields else { throw AssetStoreError.rejected("tooManyFields") }
        let fields = try normalizedFields(template.fields)
        try transaction {
            guard try count("SELECT COUNT(*) FROM feature_template WHERE id = ?", template.id) == 1 else { return }
            try execute("UPDATE feature_template SET name = ?, name_tr = ? WHERE id = ?", names.en, names.tr, template.id)
            let existing = Set(try query("SELECT id FROM feature_field WHERE template_id = ?", template.id) { Self.text($0, 0) ?? "" })
            let kept = Set(fields.map(\.id))
            for id in existing where !kept.contains(id) {
                try execute("DELETE FROM feature_field WHERE id = ?", id)
            }
            for (position, field) in fields.enumerated() {
                if existing.contains(field.id) {
                    try execute(
                        """
                        UPDATE feature_field
                        SET type = ?, title = ?, title_tr = ?, required = ?, list_multiple = ?, default_text = ?, position = ?
                        WHERE id = ?
                        """,
                        field.type.rawValue, field.title, field.titleTR, field.isRequired, field.allowsMultiple, field.defaultText, position, field.id
                    )
                } else {
                    try execute(
                        """
                        INSERT INTO feature_field(id, template_id, type, title, title_tr, required, list_multiple, default_text, position)
                        VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?)
                        """,
                        field.id, template.id, field.type.rawValue, field.title, field.titleTR, field.isRequired, field.allowsMultiple, field.defaultText, position
                    )
                }
                try execute("DELETE FROM feature_option WHERE field_id = ?", field.id)
                try execute("DELETE FROM feature_column WHERE field_id = ?", field.id)
                for (index, option) in field.options.enumerated() {
                    try execute(
                        "INSERT INTO feature_option(id, field_id, label, label_tr, position) VALUES(?, ?, ?, ?, ?)",
                        option.id, field.id, option.label, option.labelTR, index
                    )
                }
                for (index, column) in field.columns.enumerated() {
                    try execute(
                        """
                        INSERT INTO feature_column(id, field_id, type, title, title_tr, list_multiple, position)
                        VALUES(?, ?, ?, ?, ?, ?, ?)
                        """,
                        column.id, field.id, column.type.rawValue, column.title, column.titleTR, column.allowsMultiple, index
                    )
                    for (optionIndex, option) in column.options.enumerated() {
                        try execute(
                            "INSERT INTO feature_option(id, column_id, label, label_tr, position) VALUES(?, ?, ?, ?, ?)",
                            option.id, column.id, option.label, option.labelTR, optionIndex
                        )
                    }
                }
            }
            try blankInvalidValues(of: fields)
        }
    }

    func featureTemplatePlacements(_ templateID: String) throws -> [FeaturePlacement] {
        try query(
            "SELECT owner_type, owner_id FROM feature_assignment WHERE template_id = ? ORDER BY owner_type, owner_id",
            templateID
        ) {
            FeaturePlacement(owner: Self.text($0, 0) ?? "", ownerID: Self.text($0, 1) ?? "", value: "")
        }
    }

    func featureFieldPlacements(_ fieldID: String) throws -> [FeaturePlacement] {
        try query(
            "SELECT owner_type, owner_id, text_value FROM feature_value WHERE field_id = ? ORDER BY owner_type, owner_id",
            fieldID
        ) {
            FeaturePlacement(owner: Self.text($0, 0) ?? "", ownerID: Self.text($0, 1) ?? "", value: Self.text($0, 2) ?? "")
        }
    }

    func assetNames(_ ids: [String]) throws -> [String: String] {
        var names: [String: String] = [:]
        for id in ids {
            if let name = try query("SELECT name FROM asset WHERE id = ?", id, row: { Self.text($0, 0) ?? "" }).first {
                names[id] = name
            }
        }
        return names
    }

    func deleteFeatureTemplate(id: String, removeUses: Bool = false) throws {
        let used = try count("SELECT COUNT(*) FROM feature_assignment WHERE template_id = ?", id)
        if used > 0 {
            guard removeUses else { throw AssetStoreError.rejected("templateInUse|\(used)") }
            try execute("DELETE FROM feature_assignment WHERE template_id = ?", id)
        }
        try execute("DELETE FROM feature_template WHERE id = ?", id)
    }

    /// Removes one field. Stored values disappear with it. A field that was never saved is a no-op.
    func deleteFeatureField(id: String) throws {
        try execute("DELETE FROM feature_field WHERE id = ?", id)
    }

    /// Template names attached to each owner, keyed `ownerType|ownerID`. One query for the column.
    func featureLabels() throws -> [String: Bilingual] {
        let rows = try query("""
            SELECT a.owner_type, a.owner_id, t.name, t.name_tr
            FROM feature_assignment a
            JOIN feature_template t ON t.id = a.template_id
            ORDER BY t.position
            """) { (Self.text($0, 0) ?? "", Self.text($0, 1) ?? "", Self.text($0, 2) ?? "", Self.text($0, 3) ?? "") }
        var result: [String: Bilingual] = [:]
        for (owner, id, en, tr) in rows {
            let key = "\(owner)|\(id)"
            var current = result[key] ?? Bilingual(en: "", tr: "")
            let trName = tr.isEmpty ? en : tr
            current.en = current.en.isEmpty ? en : current.en + ", " + en
            current.tr = current.tr.isEmpty ? trName : current.tr + ", " + trName
            result[key] = current
        }
        return result
    }

    func featureAssignments(_ owner: FeatureOwner, _ ownerID: String) throws -> [FeatureAssignment] {
        let templates = try query(
            "SELECT template_id, includes_contents FROM feature_assignment WHERE owner_type = ? AND owner_id = ? ORDER BY template_id",
            owner.rawValue, ownerID
        ) { (Self.text($0, 0) ?? "", Self.int($0, 1) != 0) }
        let rows = try query(
            "SELECT field_id, text_value FROM feature_value WHERE owner_type = ? AND owner_id = ?",
            owner.rawValue, ownerID
        ) { (Self.text($0, 0) ?? "", Self.text($0, 1) ?? "") }
        let values = Dictionary(rows, uniquingKeysWith: { first, _ in first })
        let fields = try featureTemplates().flatMap { template in template.fields.map { (template.id, $0.id) } }
        let fieldsByTemplate = Dictionary(grouping: fields, by: { $0.0 }).mapValues { Set($0.map(\.1)) }
        return templates.map { templateID, includes in
            let ids = fieldsByTemplate[templateID] ?? []
            let stored = values.filter { ids.contains($0.key) }
            return FeatureAssignment(templateID: templateID, values: stored, includesContents: includes)
        }
    }

    func assignFeatureTemplate(_ templateID: String, to owner: FeatureOwner, ownerID: String, includesContents: Bool = false) throws {
        let templates = try featureTemplates()
        guard let template = templates.first(where: { $0.id == templateID }) else { return }
        try execute(
            "INSERT OR IGNORE INTO feature_assignment(owner_type, owner_id, template_id) VALUES(?, ?, ?)",
            owner.rawValue, ownerID, templateID
        )
        if includesContents {
            try execute(
                "UPDATE feature_assignment SET includes_contents = 1 WHERE owner_type = ? AND owner_id = ? AND template_id = ?",
                owner.rawValue, ownerID, templateID
            )
        }
        for field in template.fields where !field.defaultText.isEmpty {
            let value = (try? FeatureValues.canonical(field.defaultText, field: field)) ?? ""
            guard !value.isEmpty else { continue }
            try execute(
                "INSERT OR IGNORE INTO feature_value(owner_type, owner_id, field_id, text_value) VALUES(?, ?, ?, ?)",
                owner.rawValue, ownerID, field.id, value
            )
        }
    }

    func setFeatureValues(_ values: [String: String], owner: FeatureOwner, ownerID: String, templateID: String) throws {
        guard try count(
            "SELECT COUNT(*) FROM feature_assignment WHERE owner_type = ? AND owner_id = ? AND template_id = ?",
            owner.rawValue, ownerID, templateID
        ) == 1 else { return }
        guard let template = try featureTemplates().first(where: { $0.id == templateID }) else { return }
        let byID = Dictionary(uniqueKeysWithValues: template.fields.map { ($0.id, $0) })
        try transaction {
            for (fieldID, raw) in values {
                guard let field = byID[fieldID] else { throw AssetStoreError.rejected("badFeatureValue") }
                let text: String
                do { text = try FeatureValues.canonical(raw, field: field) }
                catch { throw AssetStoreError.rejected("badFeatureValue") }
                try execute(
                    """
                    INSERT INTO feature_value(owner_type, owner_id, field_id, text_value) VALUES(?, ?, ?, ?)
                    ON CONFLICT(owner_type, owner_id, field_id) DO UPDATE SET text_value = excluded.text_value
                    """,
                    owner.rawValue, ownerID, fieldID, text
                )
            }
        }
    }

    /// Turns the folder's "include what is inside" flag on or off for every template it has. Does not remove copies.
    func setFeatureIncludesContents(_ on: Bool, owner: FeatureOwner, ownerID: String) throws {
        try execute(
            "UPDATE feature_assignment SET includes_contents = ? WHERE owner_type = ? AND owner_id = ?",
            on, owner.rawValue, ownerID
        )
    }

    /// Gives `targets` the source's template. Values already stored on a target stay; empty fields take the source's text.
    func spreadFeatureTemplate(_ templateID: String, from sourceID: String, to targets: [String]) throws {
        guard let template = try featureTemplates().first(where: { $0.id == templateID }) else { return }
        let fieldIDs = Set(template.fields.map(\.id))
        let source = try query(
            "SELECT field_id, text_value FROM feature_value WHERE owner_type = ? AND owner_id = ?",
            FeatureOwner.asset.rawValue, sourceID
        ) { (Self.text($0, 0) ?? "", Self.text($0, 1) ?? "") }
        let values = source.filter { fieldIDs.contains($0.0) && !$0.1.isEmpty }
        for target in targets where target != sourceID {
            try assignFeatureTemplate(templateID, to: .asset, ownerID: target)
            for (fieldID, text) in values {
                try execute(
                    """
                    INSERT INTO feature_value(owner_type, owner_id, field_id, text_value) VALUES(?, ?, ?, ?)
                    ON CONFLICT(owner_type, owner_id, field_id) DO NOTHING
                    """,
                    FeatureOwner.asset.rawValue, target, fieldID, text
                )
            }
        }
    }

    func unassignFeatureTemplate(_ templateID: String, from owner: FeatureOwner, ownerID: String) throws {
        try transaction {
            try execute(
                """
                DELETE FROM feature_value
                WHERE owner_type = ? AND owner_id = ?
                  AND field_id IN (SELECT id FROM feature_field WHERE template_id = ?)
                """,
                owner.rawValue, ownerID, templateID
            )
            try execute(
                "DELETE FROM feature_assignment WHERE owner_type = ? AND owner_id = ? AND template_id = ?",
                owner.rawValue, ownerID, templateID
            )
        }
    }

    /// Drops every feature selection and value stored on this owner.
    func deleteFeatureOwner(_ owner: FeatureOwner, _ ownerID: String) throws {
        try execute("DELETE FROM feature_value WHERE owner_type = ? AND owner_id = ?", owner.rawValue, ownerID)
        try execute("DELETE FROM feature_assignment WHERE owner_type = ? AND owner_id = ?", owner.rawValue, ownerID)
    }

    private func normalizedFields(_ fields: [FeatureField]) throws -> [FeatureField] {
        var titles = Set<String>()
        return try fields.map { field in
            guard let title = Bilingual.make(en: field.title, tr: field.titleTR) else {
                throw AssetStoreError.rejected("emptyName")
            }
            guard titles.insert(title.en.lowercased()).inserted, titles.insert("tr:\(title.tr.lowercased())").inserted else {
                throw AssetStoreError.rejected("duplicateTitle")
            }
            var field = field
            field.title = title.en
            field.titleTR = title.tr
            switch field.type {
            case .list:
                field.columns = []
                field.options = try normalizedOptions(field.options)
                guard !field.options.isEmpty else { throw AssetStoreError.rejected("badFeatureValue") }
            case .table:
                field.options = []
                field.allowsMultiple = false
                field.columns = field.columns.filter {
                    Bilingual.make(en: $0.title, tr: $0.titleTR) != nil
                }
                guard (1...FeatureLimits.columns).contains(field.columns.count) else {
                    throw AssetStoreError.rejected("tooManyColumns")
                }
                field.columns = try field.columns.map { column in
                    guard column.type != .table else { throw AssetStoreError.rejected("badFeatureValue") }
                    guard let name = Bilingual.make(en: column.title, tr: column.titleTR) else {
                        throw AssetStoreError.rejected("emptyName")
                    }
                    var column = column
                    column.title = name.en
                    column.titleTR = name.tr
                    if column.type == .list {
                        column.options = try normalizedOptions(column.options)
                        guard !column.options.isEmpty else { throw AssetStoreError.rejected("badFeatureValue") }
                    } else {
                        column.options = []
                        column.allowsMultiple = false
                    }
                    return column
                }
            default:
                field.options = []
                field.columns = []
                field.allowsMultiple = false
            }
            if !field.defaultText.isEmpty {
                field.defaultText = (try? FeatureValues.canonical(field.defaultText, field: field)) ?? ""
            }
            return field
        }
    }

    private func normalizedOptions(_ options: [FeatureOption]) throws -> [FeatureOption] {
        guard options.count <= FeatureLimits.options else { throw AssetStoreError.rejected("tooManyOptions") }
        var labels = Set<String>()
        return try options.map { option in
            guard let label = Bilingual.make(en: option.label, tr: option.labelTR) else {
                throw AssetStoreError.rejected("emptyName")
            }
            guard labels.insert(label.en.lowercased()).inserted else { throw AssetStoreError.rejected("duplicateTitle") }
            return FeatureOption(id: option.id, label: label.en, labelTR: label.tr)
        }
    }

    private func blankInvalidValues(of fields: [FeatureField]) throws {
        for field in fields {
            let rows = try query(
                "SELECT owner_type, owner_id, text_value FROM feature_value WHERE field_id = ?",
                field.id
            ) { (Self.text($0, 0) ?? "", Self.text($0, 1) ?? "", Self.text($0, 2) ?? "") }
            for (owner, ownerID, raw) in rows {
                let text = (try? FeatureValues.canonical(raw, field: field)) ?? ""
                if text != raw {
                    try execute(
                        "UPDATE feature_value SET text_value = ? WHERE owner_type = ? AND owner_id = ? AND field_id = ?",
                        text, owner, ownerID, field.id
                    )
                }
            }
        }
    }
}
