import Foundation

/// One MCP session. Requests arrive as JSON-RPC objects; notifications produce no reply.
actor MCPServer {
    static let latestProtocol = "2025-11-25"
    static let supportedProtocols: Set<String> = [
        "2024-11-05",
        "2025-03-26",
        "2025-06-18",
        "2025-11-25",
    ]

    private let tools: LibraryTools
    private var initialized = false

    init(tools: LibraryTools) {
        self.tools = tools
    }

    /// Returns the response line, or nil when the message is a notification.
    func handle(_ line: String) async -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let message = MCPJSON.object(from: trimmed) else {
            return error(id: nil, code: -32700, message: "Parse error")
        }
        let id = message["id"]
        let method = MCPJSON.text(message["method"])
        guard message["jsonrpc"] as? String == "2.0", let method else {
            if id == nil { return nil }
            return error(id: id, code: -32600, message: "Invalid request")
        }
        if id == nil { return nil }

        switch method {
        case "initialize":
            initialized = true
            let requested = MCPJSON.text((message["params"] as? [String: Any])?["protocolVersion"])
            let version = requested.flatMap { Self.supportedProtocols.contains($0) ? $0 : nil } ?? Self.latestProtocol
            return result(id: id, [
                "protocolVersion": version,
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": "contextera", "version": "1.0"],
                "instructions": "Contextera is a local library of contexts, sets, and indexed files. Read with the list and search tools. create_context writes a new context.",
            ])
        case "ping":
            return result(id: id, [:])
        case "tools/list":
            guard initialized else { return error(id: id, code: -32002, message: "Server is not initialized") }
            return result(id: id, ["tools": LibraryTools.definitions])
        case "tools/call":
            guard initialized else { return error(id: id, code: -32002, message: "Server is not initialized") }
            let params = message["params"] as? [String: Any] ?? [:]
            guard let name = MCPJSON.text(params["name"]) else {
                return error(id: id, code: -32602, message: "tools/call needs a tool name")
            }
            guard LibraryTools.definitions.contains(where: { MCPJSON.text($0["name"]) == name }) else {
                return error(id: id, code: -32602, message: "Unknown tool \(name)")
            }
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            let outcome = await tools.call(name, arguments: arguments)
            return result(id: id, [
                "content": [["type": "text", "text": outcome.text]],
                "isError": outcome.isError,
            ])
        default:
            return error(id: id, code: -32601, message: "Method not found")
        }
    }

    private func result(id: Any?, _ value: [String: Any]) -> String {
        MCPJSON.line(["jsonrpc": "2.0", "id": id ?? NSNull(), "result": value])
    }

    private func error(id: Any?, code: Int, message: String) -> String {
        MCPJSON.line([
            "jsonrpc": "2.0",
            "id": id ?? NSNull(),
            "error": ["code": code, "message": message],
        ])
    }
}
