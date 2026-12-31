import Foundation

/// One local server process, regardless of how many descriptors share a socket.
public struct MCPRelay: Identifiable, Sendable {
  public let id: ProcessKey
  public let footprint: UInt64?
  public let server: String
  public let agent: String
  public let parent: ProcessKey?
  public let directory: String?
  public let connections: Set<SocketInfo>?
  public let integrated: Bool
  public let canDisconnect: Bool

  public var project: String {
    if integrated { return "Agent intégré" }
    guard let directory else { return "Dossier inconnu" }
    return URL(fileURLWithPath: directory).lastPathComponent
  }

  public func matches(_ query: String) -> Bool {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
    return q.isEmpty || [server, agent, directory ?? "", project, "MCP"].contains { $0.localizedCaseInsensitiveContains(q) }
      || String(id.pid) == q || connections?.contains { $0.remotePort.map(String.init) == q } == true
  }

  public func sameTarget(as other: MCPRelay) -> Bool {
    canDisconnect && other.canDisconnect && id == other.id && parent == other.parent
      && server == other.server && directory == other.directory && agent == other.agent
  }

  private static let clients: Set<String> = ["codex", "claude", "opencode", "cursor", "code", "gemini"]

  public static func detect(_ processes: [Int32: ProcessSample], owner: UInt32) -> [MCPRelay] {
    processes.values.compactMap { p -> MCPRelay? in
      guard p.uid == owner, p.pid > 1, let args = p.arguments, !args.isEmpty else { return nil }
      let name = p.name.lowercased()
      let solid = name == "solidcraft" || name == "solidcraft-cli"
      let server: String
      if solid {
        guard args.dropFirst().starts(with: name == "solidcraft" ? ["--cli", "mcp"] : ["mcp"]) else { return nil }
        server = "SolidCraft"
      } else {
        guard let label = serverLabel(name, args) else { return nil }
        server = label
      }
      let parent = processes[p.ppid].flatMap { $0.uid == owner && $0.key.startTime <= p.key.startTime ? $0 : nil }
      var ancestor = parent
      var agent = parent?.name ?? "Inconnu"
      for _ in 0..<8 {
        guard let current = ancestor else { break }
        if clients.contains(current.name.lowercased()) {
          agent = current.name
          break
        }
        ancestor = processes[current.ppid].flatMap { $0.uid == owner ? $0 : nil }
      }
      let integrated = solid && p.cwd?.contains("/SolidCraft/agent-chat/") == true
      let direct = clients.contains(parent?.name.lowercased() ?? "")
      let sockets = p.sockets.map { Set($0.filter { $0.proto == .tcp && !$0.isListening && $0.remotePort != nil }) }
      return MCPRelay(id: p.key, footprint: p.footprint, server: server, agent: agent, parent: parent?.key,
                      directory: p.cwd, connections: sockets, integrated: integrated,
                      canDisconnect: direct && !integrated && p.cwd?.hasPrefix("/") == true
                        && !args.contains(where: { $0 == "--http" || $0.hasPrefix("--http=") }) && (solid || isServerName(name)))
    }.sorted { ($0.server != "SolidCraft" ? 1 : 0, $0.project, $0.id.pid)
             < ($1.server != "SolidCraft" ? 1 : 0, $1.project, $1.id.pid) }
  }

  private static func isServerName(_ name: String) -> Bool {
    name.hasPrefix("mcp-") || name.hasSuffix("-mcp") || name.hasSuffix("_mcp") || name == "mcp"
  }

  private static func serverLabel(_ name: String, _ args: [String]) -> String? {
    if isServerName(name) { return name }
    if ["codex", "claude"].contains(name), args.dropFirst().first == "mcp-server" { return name + " mcp-server" }
    if name == "node", let title = args.first?.lowercased(), isServerName(title),
       title.allSatisfy({ $0.isLetter || $0.isNumber || "-_".contains($0) }) { return title }
    guard ["node", "npx", "bun", "uvx", "uv", "python", "python3", "deno"].contains(name),
          let script = args.dropFirst().first(where: { !["-y", "--yes", "run", "-m"].contains($0) }),
          !script.hasPrefix("-"), !script.contains(":"), !script.contains("=") else { return nil }
    let parts = script.lowercased().split(separator: "/")
    guard let last = parts.last else { return nil }
    let base = String(last.prefix { $0 != "@" }).split(separator: ".").first.map(String.init) ?? ""
    if isServerName(base) || (parts.contains("@modelcontextprotocol") && base.hasPrefix("server-")) { return base }
    if ["index.js", "main.js"].contains(last), parts.count >= 3,
       ["dist", "build"].contains(parts[parts.count - 2]) {
      let package = String(parts[parts.count - 3])
      if isServerName(package) { return package }
    }
    return nil
  }
}

public struct MCPGroup: Identifiable, Sendable {
  public let id: String
  public let relays: [MCPRelay]
  public var total: UInt64 { relays.compactMap(\.footprint).reduce(0, +) }
  public var partial: Bool { relays.contains { $0.footprint == nil } }

  public static func groups(_ relays: [MCPRelay]) -> [MCPGroup] {
    Dictionary(grouping: relays, by: \.server).map { MCPGroup(id: $0.key, relays: $0.value) }
      .sorted { ($0.id == "SolidCraft" ? 0 : 1, $0.id) < ($1.id == "SolidCraft" ? 0 : 1, $1.id) }
  }
}
