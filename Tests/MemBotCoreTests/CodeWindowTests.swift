import Testing
@testable import MemBotCore

private let statusText = """
    0  999999  10  window [13] (hardware · lab260-motor — editor)
    0  999999  11  extension-host [13]
    0  999999  12  file-watcher [13]
    0  999999  14  pty-host
    0  999999  20  window [2] (file — other — Visual Studio Code)
    0  999999  21  shared-process
"""
private func helper(_ pid: Int32, _ bytes: UInt64) -> ProcessSample {
  proc(pid, ppid: 2, name: "Code Helper", path: "/Applications/Visual Studio Code.app/Contents/Frameworks/Code Helper", footprint: bytes)
}

private let samples: [Int32: ProcessSample] = [
  10: helper(10, 100), 11: helper(11, 20), 12: helper(12, 10), 14: helper(14, 1000),
  13: proc(13, ppid: 11, name: "python", footprint: 700, cwd: "/projects/other"),
  15: proc(15, ppid: 14, name: "zsh", footprint: 30, cwd: "/projects/lab260-motor"),
  16: proc(16, ppid: 15, name: "task", footprint: 40),
  17: proc(17, ppid: 14, name: "sh", footprint: 5, cwd: "/projects/other-copy"),
  18: proc(18, ppid: 1, name: "python", footprint: 900, cwd: "/projects/lab260-motor"),
  20: helper(20, 200), 21: helper(21, 1000)
]

@Test func codeWindowUsesMacMemoryAndAvoidsDoubleCounting() throws {
  let index = CodeInventory(status: statusText, processes: samples, owner: 501)
  let windows = index.windows(in: samples, owner: 501)
  #expect(windows.map(\.total) == [900, 200, 5])
  let first = try #require(windows.first)
  #expect(first.project == "lab260-motor")
  #expect(first.tasks.first?.name == "python")
  #expect(first.tasks.first?.estimated == false)
  #expect(first.tasks.filter(\.estimated).count == 2)
  #expect(windows.last?.number == -1)
}

@Test func staleWindowAndMissingMemory() {
  let index = CodeInventory(status: statusText, processes: samples, owner: 501)
  var next = samples
  next[10] = proc(10, ppid: 2, name: "other", start: 5)
  next[25] = proc(25, ppid: 20, name: "worker", footprint: nil)
  let windows = index.windows(in: next, owner: 501)
  #expect(!windows.contains { $0.number == 13 })
  #expect(windows.first?.partial == true)
  #expect(index.windows(in: next, owner: 502).isEmpty)
}

@Test func ambiguousTerminalAndFolderMetadata() {
  let status = statusText + """

  |  Window (file — other — Visual Studio Code)
  |    Folder (lab260-motor): 40 files
  """
  let windows = CodeInventory(status: status, processes: samples, owner: 501).windows(in: samples, owner: 501)
  #expect(windows.filter { $0.project == "lab260-motor" }.count == 2)
  #expect(windows.first { $0.number == -1 }?.total == 75)
}

@Test func mcpGroupingKeepsFilteredTotals() {
  let processes: [Int32: ProcessSample] = [
    25: proc(25, ppid: 1, name: "SolidCraft", footprint: 100, args: ["SolidCraft", "--cli", "mcp"]),
    26: proc(26, ppid: 1, name: "SolidCraft", footprint: 200, args: ["SolidCraft", "--cli", "mcp"]),
    27: proc(27, ppid: 1, name: "demo-mcp", footprint: nil, args: ["demo-mcp"])
  ]
  let relays = MCPRelay.detect(processes, owner: 501)
  let groups = MCPGroup.groups(relays)
  #expect(groups.map(\.id) == ["SolidCraft", "demo-mcp"])
  #expect(groups.first?.total == 300)
  #expect(groups.last?.partial == true)
  #expect(MCPGroup.groups(relays.filter { $0.matches("25") }).first?.total == 100)
}
