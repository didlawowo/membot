import Foundation

/// Only the project and stable process identities survive the status read.
/// Memory comes from macOS, never from the CLI's platform-dependent columns.
public struct CodeInventory: Sendable {
  private struct Anchor: Sendable {
    let key: ProcessKey
    let window: Int?
    let role: String
  }
  private let anchors: [Int32: Anchor]
  private let projects: [Int: String]

  public init(status: String, processes: [Int32: ProcessSample], owner: UInt32) {
    var roots = [Int32: Anchor]()
    var names = [Int: String]()
    var titles = [String: Set<Int>]()
    var folders = [Int: Set<String>]()
    var current: Int?
    for line in status.split(whereSeparator: \.isNewline) {
      let text = line.trimmingCharacters(in: .whitespaces)
      if text.hasPrefix("|") {
        let detail = text.dropFirst().trimmingCharacters(in: .whitespaces)
        if detail.hasPrefix("Window (") {
          let matches = titles[String(detail.dropFirst(8).dropLast())]
          current = matches?.count == 1 ? matches?.first : nil
        } else if let current, detail.hasPrefix("Folder ("), let end = detail.range(of: "): ") {
          let folder = String(detail[..<end.lowerBound].dropFirst(8))
          if !folder.isEmpty { folders[current, default: []].insert(folder) }
        }
        continue
      }
      let fields = text.split(maxSplits: 3, whereSeparator: \.isWhitespace)
      guard fields.count == 4, let pid = Int32(fields[2]), let p = processes[pid],
            p.uid == owner, p.path.contains("/Visual Studio Code.app/Contents/") else { continue }
      let label = fields[3].trimmingCharacters(in: .whitespaces)
      if label == "pty-host" || label == "ptyHost" {
        roots[pid] = Anchor(key: p.key, window: nil, role: "Terminal")
        continue
      }
      guard let open = label.range(of: " ["), let end = label.firstIndex(of: "]"),
            open.upperBound < end, let number = Int(label[open.upperBound..<end]) else { continue }
      let role: String
      switch label[..<open.lowerBound] {
      case "window":
        role = "Fenêtre"
        let tail = label[label.index(after: end)...].trimmingCharacters(in: .whitespaces)
        let title = tail.hasPrefix("(") && tail.hasSuffix(")") ? String(tail.dropFirst().dropLast()) : tail
        titles[title, default: []].insert(number)
        // Custom project titles and standard "file — project — Visual Studio Code".
        let parts = title.components(separatedBy: " — ").filter { $0 != "Visual Studio Code" }
        let custom = parts.first?.components(separatedBy: " · ") ?? []
        names[number] = (custom.count > 1 ? custom.last : parts.last) ?? ""
      case "extension-host", "extensionHost": role = "Extensions"
      case "file-watcher", "fileWatcher": role = "Fichiers"
      default: continue
      }
      roots[pid] = Anchor(key: p.key, window: number, role: role)
    }
    for (number, set) in folders where set.count == 1 { names[number] = set.first }
    anchors = roots
    projects = names
  }

  public func windows(in processes: [Int32: ProcessSample], owner: UInt32) -> [CodeWindow] {
    var active = [Int: ProcessKey]()
    for anchor in anchors.values where anchor.role == "Fenêtre" {
      if let number = anchor.window, processes[anchor.key.pid]?.key == anchor.key {
        active[number] = anchor.key
      }
    }
    var rows = [Int: [CodeTask]]()
    for sample in processes.values where sample.uid == owner {
      var cursor = sample
      var visited = Set<Int32>()
      var lineage = [ProcessSample]()
      while visited.insert(cursor.pid).inserted {
        if let root = anchors[cursor.pid], root.key == cursor.key {
          guard root.window != nil || sample.pid != cursor.pid else { break }
          var terminal: Int?
          if root.window == nil {
            for ancestor in lineage {
              guard let cwd = ancestor.cwd else { continue }
              let components = cwd.split(separator: "/")
              let matches = active.keys.filter { number in
                guard let name = projects[number], !name.isEmpty else { return false }
                return components.contains { $0 == name }
              }
              if matches.count == 1 { terminal = matches.first }
              if !matches.isEmpty { break }
            }
          }
          let number = root.window ?? terminal ?? -1
          guard active[number] != nil || number == -1 else { break }
          rows[number, default: []].append(CodeTask(sample: sample, role: root.role, estimated: root.window == nil && terminal != nil))
          break
        }
        lineage.append(cursor)
        guard cursor.ppid > 1, let parent = processes[cursor.ppid],
              parent.uid == owner, parent.key.startTime <= cursor.key.startTime else { break }
        cursor = parent
      }
    }
    return rows.compactMap { number, tasks in
      guard let key = active[number] ?? anchors.values.first(where: { $0.window == nil })?.key else { return nil }
      let name = projects[number] ?? ""
      return CodeWindow(id: key, number: number, project: number == -1 ? "Terminaux non attribués" :
        (name.isEmpty ? "Sans dossier" : name), tasks: tasks.sorted {
          ($0.sample.footprint ?? 0, $1.id.pid) > ($1.sample.footprint ?? 0, $0.id.pid)
        })
    }.sorted { ($0.total, $1.number) > ($1.total, $0.number) }
  }
}

public struct CodeTask: Identifiable, Sendable {
  public let sample: ProcessSample
  public let role: String
  public let estimated: Bool
  public var id: ProcessKey { sample.key }
  public var name: String {
    if sample.path.contains("/Visual Studio Code.app/Contents/") && sample.name.hasPrefix("Code Helper") {
      return "VS Code · " + role
    }
    return sample.name
  }
}

public struct CodeWindow: Identifiable, Sendable {
  public let id: ProcessKey
  public let number: Int
  public let project: String
  public let tasks: [CodeTask]
  public var total: UInt64 { tasks.compactMap(\.sample.footprint).reduce(0, +) }
  public var partial: Bool { tasks.contains { $0.sample.footprint == nil } }
  public var estimated: Bool { tasks.contains(where: \.estimated) }
}
