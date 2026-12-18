import Foundation

/// The window and the MCP server are two launches of the same signed app.
/// `--mcp` keeps stdout for JSON-RPC and never opens the window.
if CommandLine.arguments.contains("--mcp") {
    await MCPHost.run()
} else {
    ContexteraApp.main()
}
