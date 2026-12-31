import Testing
@testable import MemBotCore

private let cli = ["SolidCraft", "--cli", "mcp"]
private func detect(_ args: [String]? = cli, cwd: String? = "/projects/demo", start: UInt64 = 3,
                    parentStart: UInt64 = 1, uid: UInt32 = 501, sockets: [SocketInfo]? = nil,
                    name: String = "SolidCraft") -> [MCPRelay] {
  MCPRelay.detect([
    11: proc(11, ppid: 1, name: "codex", start: parentStart),
    12: proc(12, ppid: 11, name: name, uid: uid, start: start, args: args, cwd: cwd, sockets: sockets)
  ], owner: 501)
}

@Test func excludesWindowsPromptsAndForeignUsers() {
  #expect(detect(nil).isEmpty)
  #expect(detect(["SolidCraft"]).isEmpty)
  #expect(detect(["SolidCraft", "--crash-watch"]).isEmpty)
  #expect(detect(["claude", "explain mcp"], name: "claude").isEmpty)
  #expect(detect(uid: 502).isEmpty)
}

@Test func onlyStableExternalTargetsAreActionable() throws {
  let relay = try #require(detect().first)
  #expect(relay.server == "SolidCraft" && relay.agent == "codex")
  #expect(relay.project == "demo" && relay.connections == nil)
  #expect(relay.sameTarget(as: relay))
  let integrated = try #require(detect(cwd: "/Library/Application Support/SolidCraft/agent-chat/work").first)
  #expect(integrated.integrated && !integrated.canDisconnect)
  #expect(detect(cwd: nil).first?.canDisconnect == false)
  #expect(detect(cli + ["--http=localhost"]).first?.canDisconnect == false)
  for changed in [detect(start: 4), detect(parentStart: 2), detect(cwd: "/projects/elsewhere")] {
    let other = try #require(changed.first)
    #expect(!relay.sameTarget(as: other))
  }
}

@Test func countsDistinctTCPLinksAndFilters() throws {
  let tcp = SocketInfo(proto: .tcp, localAddress: "127.0.0.1", localPort: 50123,
                       remoteAddress: "127.0.0.1", remotePort: 27878, isListening: false)
  let listener = SocketInfo(proto: .tcp, localAddress: "::", localPort: 50001,
                            remoteAddress: nil, remotePort: nil, isListening: true)
  let relay = try #require(detect(sockets: [tcp, tcp, listener]).first)
  #expect(relay.connections?.count == 1)
  for term in ["demo", "CODEX", "solidcraft", "27878", "12"] { #expect(relay.matches(term)) }
  #expect(!relay.matches("50001"))
}

@Test func nodeServersRemainReadOnly() throws {
  for args in [["node", "/tasks/printer-mcp/dist/index.js"], ["chrome-devtools-mcp"],
               ["node", "/bin/mcp-server-example"]] {
    let relay = try #require(detect(args, name: "node").first)
    #expect(!relay.canDisconnect)
  }
}
