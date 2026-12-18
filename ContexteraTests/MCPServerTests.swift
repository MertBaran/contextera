import XCTest
@testable import Contextera

final class MCPServerTests: XCTestCase {
    func testInitializeListsToolsAndCreatesAContextInMemory() async throws {
        let store = try AssetStore(url: nil)
        let server = MCPServer(tools: LibraryTools(store: store))

        let denied = await server.handle(#"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#)
        let deniedObject = try XCTUnwrap(MCPJSON.object(from: try XCTUnwrap(denied)))
        XCTAssertEqual((deniedObject["error"] as? [String: Any])?["code"] as? Int, -32002)

        let initialized = await server.handle(
            #"{"jsonrpc":"2.0","id":2,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"test","version":"1"}}}"#
        )
        let initializedObject = try XCTUnwrap(MCPJSON.object(from: try XCTUnwrap(initialized)))
        let result = try XCTUnwrap(initializedObject["result"] as? [String: Any])
        XCTAssertEqual(result["protocolVersion"] as? String, "2025-06-18")
        let initializedNotice = await server.handle(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#)
        XCTAssertNil(initializedNotice)

        let listed = await server.handle(#"{"jsonrpc":"2.0","id":3,"method":"tools/list"}"#)
        let listedObject = try XCTUnwrap(MCPJSON.object(from: try XCTUnwrap(listed)))
        let tools = try XCTUnwrap((listedObject["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        XCTAssertEqual(Set(tools.compactMap { $0["name"] as? String }), [
            "list_workspaces", "list_kinds", "list_contexts", "list_sets", "search_files", "create_context",
        ])

        let created = await server.handle(
            #"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"create_context","arguments":{"title":"MCP notes"}}}"#
        )
        let createdObject = try XCTUnwrap(MCPJSON.object(from: try XCTUnwrap(created)))
        let createdResult = try XCTUnwrap(createdObject["result"] as? [String: Any])
        XCTAssertEqual(createdResult["isError"] as? Bool, false)
        let contexts = try await store.contexts()
        XCTAssertEqual(contexts.map(\.title), ["MCP notes"])

        let empty = await server.handle(
            #"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"create_context","arguments":{"title":"  "}}}"#
        )
        let emptyObject = try XCTUnwrap(MCPJSON.object(from: try XCTUnwrap(empty)))
        XCTAssertEqual((emptyObject["result"] as? [String: Any])?["isError"] as? Bool, true)
        let remaining = try await store.contexts()
        XCTAssertEqual(remaining.count, 1)
    }
}
