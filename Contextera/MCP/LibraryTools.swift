import Foundation

/// Tools an MCP client can call. Each one reads or writes through `AssetStore`, the same store the window uses.
struct LibraryTools: Sendable {
    let store: AssetStore

    static let definitions: [[String: Any]] = [
        tool(
            "list_workspaces",
            "List the folders Contextera has indexed.",
            properties: [:]
        ),
        tool(
            "list_kinds",
            "List context kinds. A new context uses one of these ids.",
            properties: [:]
        ),
        tool(
            "list_contexts",
            "List contexts. An optional query keeps titles that contain the text.",
            properties: [
                "query": ["type": "string", "description": "Title text to keep. Empty returns every context."]
            ]
        ),
        tool(
            "list_sets",
            "List sets. An optional query keeps names that contain the text.",
            properties: [
                "query": ["type": "string", "description": "Name text to keep. Empty returns every set."]
            ]
        ),
        tool(
            "search_files",
            "Find indexed files and folders whose name contains the text.",
            properties: [
                "name": ["type": "string", "description": "Text contained in the file or folder name."]
            ],
            required: ["name"]
        ),
        tool(
            "create_context",
            "Create a context in the library. The open window shows it after the next reload.",
            properties: [
                "title": ["type": "string", "description": "Context title."],
                "kind": ["type": "string", "description": "Kind id from list_kinds. The first kind is used when this is omitted."]
            ],
            required: ["title"]
        ),
    ]

    func call(_ name: String, arguments: [String: Any]) async -> (text: String, isError: Bool) {
        do {
            switch name {
            case "list_workspaces":
                let rows = try await store.workspaces().map { workspace in
                    ["id": workspace.id, "name": workspace.name, "path": workspace.path]
                }
                return (MCPJSON.line(["workspaces": rows]), false)
            case "list_kinds":
                let rows = try await store.kinds().map { kind in
                    ["id": kind.id, "name": kind.name, "nameTR": kind.nameTR]
                }
                return (MCPJSON.line(["kinds": rows]), false)
            case "list_contexts":
                let query = MCPJSON.text(arguments["query"]) ?? ""
                let rows = try await store.contexts()
                    .filter { query.isEmpty || $0.title.localizedStandardContains(query) }
                    .map { context in
                        [
                            "id": context.id,
                            "title": context.title,
                            "kind": context.kindID,
                            "status": context.status.name,
                        ] as [String: Any]
                    }
                return (MCPJSON.line(["contexts": rows]), false)
            case "list_sets":
                let query = MCPJSON.text(arguments["query"]) ?? ""
                let rows = try await store.collections()
                    .filter { query.isEmpty || $0.name.localizedStandardContains(query) }
                    .map { item in
                        ["id": item.id, "name": item.name, "description": item.description] as [String: Any]
                    }
                return (MCPJSON.line(["sets": rows]), false)
            case "search_files":
                let name = (MCPJSON.text(arguments["name"]) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return ("search_files needs a name.", true) }
                let roots = try await store.workspaces().map(\.path)
                let hits = try await store.searchAssets(
                    name: name, roots: roots, collectionID: nil, contextID: nil, excluding: nil
                )
                let rows = hits.map { node in
                    ["id": node.id, "name": node.name, "path": node.path, "kind": node.kind.rawValue] as [String: Any]
                }
                return (MCPJSON.line(["files": rows]), false)
            case "create_context":
                let title = (MCPJSON.text(arguments["title"]) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { return ("create_context needs a title.", true) }
                let kinds = try await store.kinds()
                let requested = MCPJSON.text(arguments["kind"])
                let kindID = requested ?? kinds.first?.id
                guard let kindID, kinds.contains(where: { $0.id == kindID }) else {
                    return ("No context kind matches that id.", true)
                }
                let created = try await store.createContext(kindID: kindID, title: title)
                return (MCPJSON.line(["id": created.id, "title": created.title, "kind": created.kindID]), false)
            default:
                return ("Unknown tool \(name).", true)
            }
        } catch {
            return (String(describing: error), true)
        }
    }

    private static func tool(
        _ name: String,
        _ description: String,
        properties: [String: [String: String]],
        required: [String] = []
    ) -> [String: Any] {
        var schema: [String: Any] = [
            "type": "object",
            "properties": properties,
        ]
        if !required.isEmpty { schema["required"] = required }
        return [
            "name": name,
            "description": description,
            "inputSchema": schema,
        ]
    }
}
