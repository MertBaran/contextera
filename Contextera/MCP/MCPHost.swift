import Foundation

/// Stdio loop for `contextera --mcp`. The library stays inside the app sandbox, so the server runs as the app itself.
enum MCPHost {
    static func run() async {
        let store: AssetStore
        do {
            if CommandLine.arguments.contains("--uitest") {
                store = try AssetStore(url: nil)
            } else {
                store = try AssetStore.openDefault()
            }
        } catch {
            FileHandle.standardError.write(Data("contextera mcp: \(error)\n".utf8))
            return
        }

        let server = MCPServer(tools: LibraryTools(store: store))
        while let line = readLine(strippingNewline: true) {
            guard let response = await server.handle(line) else { continue }
            FileHandle.standardOutput.write(Data((response + "\n").utf8))
        }
    }
}
