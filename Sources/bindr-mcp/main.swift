import Foundation
import BindrCore

// bindr-mcp: the Model Context Protocol server Claude / ChatGPT / Claude Code start over stdio.
// Usage: bindr-mcp [--library <path>]

var libraryPath = Library.defaultRoot
var args = CommandLine.arguments.dropFirst()
while let arg = args.popFirst() {
    switch arg {
    case "--library":
        if let p = args.popFirst() {
            libraryPath = URL(fileURLWithPath: (p as NSString).expandingTildeInPath, isDirectory: true)
        }
    case "--version":
        print("bindr-mcp \(BindrInfo.version)")
        exit(0)
    case "--help", "-h":
        print("Usage: bindr-mcp [--library <path>]\nServes a Bindr library to AI apps over stdio (MCP).")
        exit(0)
    default:
        FileHandle.standardError.write(Data("bindr-mcp: unknown argument \(arg)\n".utf8))
    }
}

let server = MCPServer(library: Library(root: libraryPath))
server.run()
