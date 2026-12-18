import Foundation

/// Which AI apps have used Bindr recently. Written by `bindr-mcp`, read by the app.
public struct MCPStatus: Codable, Sendable, Equatable {
    public struct Client: Codable, Sendable, Equatable {
        public var name: String
        public var lastUsed: String
        enum CodingKeys: String, CodingKey { case name, lastUsed = "last_used" }
    }

    public var clients: [String: Client] = [:]

    public init() {}

    public static func load(_ library: Library) -> MCPStatus {
        guard let data = try? Data(contentsOf: library.statusFile),
              let s = try? JSONDecoder().decode(MCPStatus.self, from: data) else { return MCPStatus() }
        return s
    }

    /// Records a heartbeat for an MCP client (`clientInfo.name`).
    public static func touch(_ library: Library, client: String) {
        var s = load(library)
        let key = AIApp.from(clientName: client)?.rawValue ?? client
        s.clients[key] = Client(name: client, lastUsed: BindrDate.stamp())
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(s) {
            try? FileManager.default.ensureDirectory(library.metaDir)
            try? data.write(to: library.statusFile, options: .atomic)
        }
    }

    public func lastUsed(_ app: AIApp) -> Date? {
        clients[app.rawValue].flatMap { BindrDate.parse($0.lastUsed) }
    }
}

/// The AI apps Bindr can connect to.
public enum AIApp: String, Sendable, CaseIterable, Identifiable, Codable {
    case claude, chatgpt
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .claude: "Claude"
        case .chatgpt: "ChatGPT"
        }
    }

    public var bundleIdentifier: String {
        switch self {
        case .claude: "com.anthropic.claudefordesktop"
        case .chatgpt: "com.openai.chat"
        }
    }

    public var downloadURL: URL {
        switch self {
        case .claude: URL(string: "https://claude.ai/download")!
        case .chatgpt: URL(string: "https://openai.com/chatgpt/download/")!
        }
    }

    /// Maps an MCP `clientInfo.name` to an app.
    public static func from(clientName: String) -> AIApp? {
        let n = clientName.lowercased()
        if n.contains("claude") { return .claude }
        if n.contains("chatgpt") || n.contains("codex") || n.contains("openai") { return .chatgpt }
        return nil
    }
}

/// Writes the config entries that let Claude Desktop, ChatGPT/Codex and Claude Code start `bindr-mcp`.
public enum Connections {
    public static var claudeConfigURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/Claude/claude_desktop_config.json")
    }

    public static var codexConfigURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/config.toml")
    }

    public static func isConfigured(_ app: AIApp) -> Bool {
        switch app {
        case .claude:
            guard let data = try? Data(contentsOf: claudeConfigURL),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let servers = json["mcpServers"] as? [String: Any] else { return false }
            return servers["bindr"] != nil
        case .chatgpt:
            let text = (try? String(contentsOf: codexConfigURL, encoding: .utf8)) ?? ""
            return text.contains("[mcp_servers.bindr]")
        }
    }

    public static func connect(_ app: AIApp, server: URL, library: Library) throws {
        switch app {
        case .claude: try connectClaude(server: server, library: library)
        case .chatgpt: try connectCodex(server: server, library: library)
        }
    }

    /// Adds `mcpServers.bindr` to Claude Desktop's config, keeping a backup and every other entry.
    public static func connectClaude(server: URL, library: Library, configURL: URL = claudeConfigURL) throws {
        var json: [String: Any] = [:]
        if let data = try? Data(contentsOf: configURL), !data.isEmpty {
            guard let existing = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw BindrError.invalid("Claude's settings file isn't valid, so Bindr left it alone.")
            }
            json = existing
            try backup(configURL)
        }
        var servers = json["mcpServers"] as? [String: Any] ?? [:]
        servers["bindr"] = ["command": server.path, "args": ["--library", library.root.path]]
        json["mcpServers"] = servers
        let data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try FileManager.default.ensureDirectory(configURL.deletingLastPathComponent())
        try data.write(to: configURL, options: .atomic)
    }

    /// Adds or replaces the `[mcp_servers.bindr]` table in `~/.codex/config.toml` (shared by ChatGPT and Codex).
    public static func connectCodex(server: URL, library: Library, configURL: URL = codexConfigURL) throws {
        var text = (try? String(contentsOf: configURL, encoding: .utf8)) ?? ""
        if !text.isEmpty { try backup(configURL) }
        let table = """
        [mcp_servers.bindr]
        command = \(tomlString(server.path))
        args = ["--library", \(tomlString(library.root.path))]

        """
        text = replacingTOMLTable("mcp_servers.bindr", in: text, with: table)
        try text.write(atomicallyTo: configURL)
    }

    /// `.mcp.json` in the library root, so Claude Code uses the same server (coding mode).
    public static func writeProjectConfig(server: URL, library: Library) throws {
        let json: [String: Any] = ["mcpServers": ["bindr": ["command": server.path, "args": ["--library", library.root.path]]]]
        let data = try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        let text = String(decoding: data, as: UTF8.self) + "\n"
        try text.writeIfChanged(to: library.projectMCPFile)
    }

    static func replacingTOMLTable(_ name: String, in text: String, with table: String) -> String {
        var lines = text.components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "[\(name)]" }) else {
            let sep = text.isEmpty || text.hasSuffix("\n\n") ? "" : (text.hasSuffix("\n") ? "\n" : "\n\n")
            return text + sep + table
        }
        var end = start + 1
        while end < lines.count {
            let t = lines[end].trimmingCharacters(in: .whitespaces)
            // Stop at the next table that isn't a sub-table of ours (e.g. [mcp_servers.bindr.env] stays ours).
            if t.hasPrefix("[") && !t.hasPrefix("[\(name).") && !t.hasPrefix("[[\(name).") { break }
            end += 1
        }
        lines.replaceSubrange(start..<end, with: table.components(separatedBy: "\n").dropLast())
        return lines.joined(separator: "\n")
    }

    static func tomlString(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private static func backup(_ url: URL) throws {
        let stamp = BindrDate.stamp().replacingOccurrences(of: ":", with: "-")
        let dest = url.deletingLastPathComponent().appending(path: url.lastPathComponent + ".bindr-backup-\(stamp)")
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.copyItem(at: url, to: dest)
    }
}
