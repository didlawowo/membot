import Darwin
import MemBotCore
import os

/// Re-read the launch arguments and parent at confirmation, outside the monitor cache.
public func disconnectRelays(_ requested: [MCPRelay]) -> Int {
  let log = Logger(subsystem: "local.membot", category: "MCP")
  let owner = getuid()
  let targets = Set(requested.map(\.id))
  var live = [Int32: ProcessSample]()
  for p in SystemReader.listProcesses() where p.uid == owner {
    if targets.contains(p.key) {
      live[p.pid] = ProcessSample(key: p.key, ppid: p.ppid, uid: owner, name: p.name, path: p.path,
                                 arguments: SystemReader.arguments(p.pid), cwd: SystemReader.cwd(p.pid))
    } else {
      live[p.pid] = p
    }
  }
  var sent = 0
  for relay in MCPRelay.detect(live, owner: owner) where requested.contains(where: { $0.sameTarget(as: relay) }) {
    if sendSignal(SIGTERM, to: relay.id) == .sent { sent += 1 }
  }
  if sent != requested.count { log.warning("MCP disconnect skipped or denied for \(requested.count - sent) processes") }
  return sent
}
