import Foundation
import BindrCore

/// A small JSON-RPC 2.0 loop over stdin/stdout (newline-delimited), implementing the MCP
/// methods Bindr needs: tools, prompts and resources.
final class MCPServer {
    static let supportedProtocols = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    let library: Library
    let tools: BindrTools
    var clientName = "unknown"

    init(library: Library) {
        self.library = library
        self.tools = BindrTools(library: library)
    }

    func run() {
        while let line = readLine(strippingNewline: true) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            guard let data = trimmed.data(using: .utf8),
                  let message = try? JSONSerialization.jsonObject(with: data) else {
                send(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Parse error"]])
                continue
            }
            if let batch = message as? [[String: Any]] {
                let replies = batch.compactMap(handle)
                if !replies.isEmpty { sendRaw(replies) }
            } else if let request = message as? [String: Any], let reply = handle(request) {
                send(reply)
            }
        }
    }

    /// Returns a response for requests, nil for notifications.
    func handle(_ request: [String: Any]) -> [String: Any]? {
        let id = request["id"]
        let method = request["method"] as? String ?? ""
        let params = request["params"] as? [String: Any] ?? [:]
        guard let id else { return nil } // notification (e.g. notifications/initialized)

        do {
            let result = try dispatch(method, params)
            return ["jsonrpc": "2.0", "id": id, "result": result]
        } catch let e as RPCError {
            return ["jsonrpc": "2.0", "id": id, "error": ["code": e.code, "message": e.message]]
        } catch {
            return ["jsonrpc": "2.0", "id": id, "error": ["code": -32603, "message": error.localizedDescription]]
        }
    }

    func dispatch(_ method: String, _ params: [String: Any]) throws -> Any {
        switch method {
        case "initialize":
            if let info = params["clientInfo"] as? [String: Any], let name = info["name"] as? String {
                clientName = name
            }
            MCPStatus.touch(library, client: clientName)
            let requested = params["protocolVersion"] as? String ?? ""
            let version = Self.supportedProtocols.contains(requested) ? requested : Self.supportedProtocols[0]
            return [
                "protocolVersion": version,
                "capabilities": ["tools": [:], "prompts": [:], "resources": [:]] as [String: Any],
                "serverInfo": ["name": "bindr", "title": "Bindr", "version": BindrInfo.version],
                "instructions": tools.serverInstructions(),
            ] as [String: Any]
        case "ping":
            return [String: Any]()
        case "tools/list":
            return ["tools": BindrTools.definitions]
        case "tools/call":
            guard let name = params["name"] as? String else { throw RPCError.invalidParams("Missing tool name.") }
            let arguments = params["arguments"] as? [String: Any] ?? [:]
            MCPStatus.touch(library, client: clientName)
            do {
                let text = try tools.call(name, arguments, agent: clientName)
                return ["content": [["type": "text", "text": text]], "isError": false] as [String: Any]
            } catch let e as RPCError where e.code == -32601 {
                throw e
            } catch {
                // Tool errors go back to the AI as text so it can recover (e.g. pick an existing course).
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                return ["content": [["type": "text", "text": message]], "isError": true] as [String: Any]
            }
        case "prompts/list":
            return ["prompts": BindrTools.promptDefinitions]
        case "prompts/get":
            guard let name = params["name"] as? String else { throw RPCError.invalidParams("Missing prompt name.") }
            return try tools.prompt(name, params["arguments"] as? [String: Any] ?? [:])
        case "resources/list":
            return ["resources": tools.resourceList()]
        case "resources/templates/list":
            return ["resourceTemplates": [[String: Any]]()]
        case "resources/read":
            guard let uri = params["uri"] as? String else { throw RPCError.invalidParams("Missing uri.") }
            return try tools.readResource(uri)
        case "logging/setLevel":
            return [String: Any]()
        default:
            throw RPCError(code: -32601, message: "Method not found: \(method)")
        }
    }

    private func send(_ object: [String: Any]) { sendRaw(object) }

    private func sendRaw(_ object: Any) {
        guard var data = try? JSONSerialization.data(withJSONObject: object, options: [.withoutEscapingSlashes]) else { return }
        data.append(0x0A)
        FileHandle.standardOutput.write(data)
    }
}

struct RPCError: Error {
    var code: Int
    var message: String

    static func invalidParams(_ m: String) -> RPCError { RPCError(code: -32602, message: m) }
}
