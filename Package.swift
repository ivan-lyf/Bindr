// swift-tools-version: 6.0
import PackageDescription

// Bindr has no third-party dependencies on purpose: everything is built on
// Apple frameworks (SwiftUI, AppKit, PDFKit, Vision, SQLite3).
let package = Package(
    name: "Bindr",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Bindr", targets: ["Bindr"]),
        .executable(name: "bindr-mcp", targets: ["bindr-mcp"]),
        .library(name: "BindrCore", targets: ["BindrCore"]),
    ],
    targets: [
        // Folder layout, models, event log, progress, search. No UI, no AppKit.
        .target(
            name: "BindrCore",
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        // File conversion (PDFKit, Vision, AppKit text importers). Used by the app only.
        .target(
            name: "BindrConvert",
            dependencies: ["BindrCore"]
        ),
        // The MCP server that Claude / ChatGPT start over stdio.
        .executableTarget(
            name: "bindr-mcp",
            dependencies: ["BindrCore"]
        ),
        // The menu bar app.
        .executableTarget(
            name: "Bindr",
            dependencies: ["BindrCore", "BindrConvert"]
        ),
        .testTarget(
            name: "BindrCoreTests",
            dependencies: ["BindrCore", "BindrConvert"]
        ),
    ]
)
