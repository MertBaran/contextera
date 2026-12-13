import Foundation

/// Who a feature template can be attached to. Files, folders and packages are all `asset`.
enum FeatureOwner: String, Sendable {
    case asset, context, kind, status, role, relation
}

enum FeatureFieldType: String, CaseIterable, Sendable {
    case text, number, date, list, table
}

enum FeatureLimits {
    static let templates = 40
    static let fields = 12
    static let columns = 8
    static let options = 40
    static let rows = 30
    static let text = 4000
    static let cell = 250
}

struct FeatureOption: Identifiable, Hashable, Sendable {
    let id: String
    var label: String
    var labelTR: String = ""
}

/// A column inside a table field. A column is never itself a table.
struct FeatureColumn: Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var titleTR: String = ""
    var type: FeatureFieldType
    var allowsMultiple: Bool = false
    var options: [FeatureOption] = []
}

struct FeatureField: Identifiable, Hashable, Sendable {
    let id: String
    var title: String
    var titleTR: String = ""
    var type: FeatureFieldType
    var isRequired: Bool = false
    var allowsMultiple: Bool = false
    var options: [FeatureOption] = []
    var columns: [FeatureColumn] = []
    /// Copied onto a new assignment when the field is still empty.
    var defaultText: String = ""
}

/// A reusable set of typed fields. Names are bilingual; an empty side copies the filled side.
struct FeatureTemplate: Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var nameTR: String = ""
    var fields: [FeatureField]
}

/// One template selected on one owner, with the text stored for each field.
struct FeatureAssignment: Identifiable, Hashable, Sendable {
    let templateID: String
    var values: [String: String]
    /// A folder passes this template on to what is inside it. Each item keeps templates and values it already has.
    var includesContents: Bool = false

    var id: String { templateID }
}

enum FeatureValueError: Error {
    case invalid
}

/// Where a template or field is currently attached.
struct FeaturePlacement: Hashable, Sendable {
    var owner: String
    var ownerID: String
    var value: String
}

struct FeatureUse: Identifiable, Hashable, Sendable {
    var owner: String
    var ownerID: String
    var name: String
    var value: String
    var id: String { "\(owner)|\(ownerID)" }
}

enum FeatureValues {
    /// Digits, one leading minus, and one decimal separator. Letters are dropped.
    static func filteredNumber(_ raw: String) -> String {
        var out = ""
        var separator = false
        for character in raw {
            if character == "-", out.isEmpty { out.append(character); continue }
            if character == "." || character == "," {
                if !separator { out.append("."); separator = true }
                continue
            }
            if character.isNumber { out.append(character) }
        }
        return out
    }

    static func canonical(_ raw: String, field: FeatureField) throws -> String {
        switch field.type {
        case .text:
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.count <= FeatureLimits.text else { throw FeatureValueError.invalid }
            return text
        case .number:
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
            guard !text.isEmpty else { return "" }
            guard let number = Double(text), number.isFinite else { throw FeatureValueError.invalid }
            return String(number)
        case .date:
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return "" }
            guard isDay(text) else { throw FeatureValueError.invalid }
            return text
        case .list:
            let ids = raw.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            let known = Set(field.options.map(\.id))
            guard Set(ids).isSubset(of: known) else { throw FeatureValueError.invalid }
            if !field.allowsMultiple && ids.count > 1 { throw FeatureValueError.invalid }
            var seen = Set<String>()
            return ids.filter { seen.insert($0).inserted }.joined(separator: "\n")
        case .table:
            return try canonicalTable(raw, columns: field.columns)
        }
    }

    static func listIDs(_ text: String) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
    }

    static func tableRows(_ text: String) -> [[String: String]] {
        guard let data = text.data(using: .utf8),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return [] }
        return rows.compactMap { row in
            guard let dict = row as? [String: Any] else { return nil }
            var out: [String: String] = [:]
            for (key, value) in dict {
                if let text = value as? String { out[key] = text }
            }
            return out
        }
    }

    static func dayString(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func day(_ text: String) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var components = DateComponents()
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        components.hour = 12
        guard let date = Calendar.current.date(from: components), dayString(date) == text else { return nil }
        return date
    }

    private static func isDay(_ text: String) -> Bool {
        day(text) != nil
    }

    private static func canonicalTable(_ raw: String, columns: [FeatureColumn]) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "[]" { return "" }
        let rows = tableRows(trimmed)
        guard rows.count <= FeatureLimits.rows else { throw FeatureValueError.invalid }
        var encodedRows: [String] = []
        for row in rows {
            var cells: [String] = []
            for column in columns {
                guard let raw = row[column.id] else { continue }
                let value = try canonicalCell(raw, column: column)
                guard !value.isEmpty else { continue }
                cells.append("\(jsonString(column.id)):\(jsonString(value))")
            }
            if !cells.isEmpty { encodedRows.append("{" + cells.joined(separator: ",") + "}") }
        }
        return encodedRows.isEmpty ? "" : "[" + encodedRows.joined(separator: ",") + "]"
    }

    private static func jsonString(_ text: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [text]),
              let wrapped = String(data: data, encoding: .utf8), wrapped.count >= 2 else { return "\"\"" }
        return String(wrapped.dropFirst().dropLast())
    }

    private static func canonicalCell(_ raw: String, column: FeatureColumn) throws -> String {
        switch column.type {
        case .text:
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.count <= FeatureLimits.cell else { throw FeatureValueError.invalid }
            return text
        case .number:
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
            guard !text.isEmpty else { return "" }
            guard let number = Double(text), number.isFinite else { throw FeatureValueError.invalid }
            return String(number)
        case .date:
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.isEmpty || isDay(text) else { throw FeatureValueError.invalid }
            return text
        case .list:
            let ids = raw.split(separator: ",", omittingEmptySubsequences: true).map { $0.trimmingCharacters(in: .whitespaces) }
            let known = Set(column.options.map(\.id))
            guard Set(ids).isSubset(of: known) else { throw FeatureValueError.invalid }
            if !column.allowsMultiple && ids.count > 1 { throw FeatureValueError.invalid }
            var seen = Set<String>()
            return ids.filter { seen.insert($0).inserted }.joined(separator: ",")
        case .table:
            throw FeatureValueError.invalid
        }
    }
}
