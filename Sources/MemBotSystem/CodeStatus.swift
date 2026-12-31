import Foundation
import MemBotCore
import os

public enum CodeStatus {
  public static func read(from processes: [Int32: ProcessSample]) async -> CodeInventory? {
    let owner = getuid()
    let bundle = "/Applications/Visual Studio Code.app/Contents/"
    guard processes.values.contains(where: { $0.uid == owner && $0.path == bundle + "MacOS/Code" }) else { return nil }
    let launcher = bundle + "Resources/app/bin/code"
    var status = await Commands.run(launcher, ["--status"], timeout: 45)
    // An overloaded editor can return a successful but empty diagnostic.
    if status?.contains("window [") == false && !Task.isCancelled {
      status = await Commands.run(launcher, ["--status"], timeout: 45)
    }
    guard let status, status.contains("window [") else {
      Logger(subsystem: "local.membot", category: "VSCode").warning("VS Code diagnostics unavailable")
      return nil
    }
    return CodeInventory(status: status, processes: processes, owner: owner)
  }
}
