import SwiftUI
import MemBotCore
import MemBotSystem

func memoryAmount(_ bytes: UInt64, partial: Bool) -> String {
  if partial && bytes == 0 { return "Non mesurée" }
  return (partial ? "≥ " : "") + formatBytes(bytes)
}

struct CodePanel: View {
  @Environment(\.colorScheme) private var scheme
  let state: MonitorState
  let query: String
  @State private var inventory: CodeInventory?
  @State private var loading = false
  @State private var failed = false
  @State private var selection: ProcessKey?
  @State private var lastRead: Date?

  var body: some View {
    let windows = inventory?.windows(in: state.snapshot.processes, owner: getuid()) ?? []
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let visible = windows.filter { window in
      term.isEmpty || window.project.localizedCaseInsensitiveContains(term)
        || window.tasks.contains { matches($0, term) }
    }
    let selected = visible.first { $0.id == selection } ?? visible.first
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label("Mémoire par fenêtre", systemImage: "macwindow").font(.title2.bold())
        Spacer()
        if loading {
          ProgressView().controlSize(.small)
          Text("Lecture des fenêtres…")
        } else if let lastRead {
          Text("Fenêtres relevées à \(lastRead, style: .time)").foregroundStyle(.secondary)
        }
        Button("Actualiser les fenêtres", systemImage: "arrow.clockwise") {
          Task { await refresh() }
        }.disabled(loading)
      }
      Text("Mémoire actualisée en direct. Les terminaux sont estimés d’après leur dossier. Les services partagés sont exclus.")
        .font(.callout).foregroundStyle(.secondary)
      if failed {
        Text("Relevé indisponible. Vérifiez que VS Code est ouvert puis actualisez les fenêtres.").foregroundStyle(UsagePalette.warning(scheme))
      }
      Divider()
      if let selected {
        HSplitView {
          List(visible, selection: Binding(get: { selected.id as ProcessKey? }, set: { selection = $0 })) { window in
            VStack(alignment: .leading, spacing: 6) {
              HStack {
                Text(window.project).font(.headline).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(memoryAmount(window.total, partial: window.partial)).monospacedDigit().bold()
              }
              ProgressView(value: Double(window.total), total: max(1, Double(visible.first?.total ?? 0)))
                .progressViewStyle(.linear).tint(UsagePalette.memory(scheme))
              HStack {
                if window.number >= 0 { Text("Fenêtre \(window.number) · \(window.tasks.count) processus") }
                if window.estimated { Text("Estimation") }
              }.font(.caption).foregroundStyle(.secondary)
            }.padding(.vertical, 7).tag(window.id)
          }.listStyle(.sidebar).frame(minWidth: 260, idealWidth: 350)
          detail(selected, term: term).frame(minWidth: 460)
        }
      } else if !loading {
        ContentUnavailableView(windows.isEmpty ? "Aucune fenêtre identifiée" : "Aucun résultat",
          systemImage: "macwindow", description: Text(windows.isEmpty ? "Ouvrez un projet local dans VS Code, puis actualisez." : "Essayez un autre projet ou nom de processus."))
      } else { Spacer() }
    }.padding(16).task { await refresh() }
  }

  private func matches(_ task: CodeTask, _ term: String) -> Bool {
    task.name.localizedCaseInsensitiveContains(term) || String(task.id.pid) == term
      || task.role.localizedCaseInsensitiveContains(term)
  }

  private func detail(_ window: CodeWindow, term: String) -> some View {
    let tasks = term.isEmpty || window.project.localizedCaseInsensitiveContains(term)
      ? window.tasks : window.tasks.filter { matches($0, term) }
    return VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(window.project).font(.title3.bold())
        Spacer()
        Text("Total · " + memoryAmount(window.total, partial: window.partial)).monospacedDigit()
      }.padding(.horizontal)
      Text("Par mémoire décroissante · \(tasks.count) sur \(window.tasks.count) processus")
        .font(.caption).foregroundStyle(.secondary).padding(.horizontal)
      List(tasks) { task in
        HStack {
          VStack(alignment: .leading, spacing: 4) {
            Text(task.name).fontWeight(.medium)
            Text("\(task.role)\(task.estimated ? " estimé" : "") · PID \(String(task.id.pid))")
              .font(.caption).foregroundStyle(.secondary)
            if let cwd = task.sample.cwd, cwd != "/" {
              Text(tilde(cwd)).lineLimit(1).truncationMode(.middle).font(.caption).foregroundStyle(.secondary).help(cwd)
            }
          }
          Spacer()
          Text(task.sample.footprint.map(formatBytes) ?? "Non mesurée").monospacedDigit()
        }.padding(.vertical, 4)
      }.listStyle(.plain)
    }.padding(.top, 8)
  }

  private func refresh() async {
    guard !loading else { return }
    loading = true
    defer { loading = false }
    let result = await CodeStatus.read(from: state.snapshot.processes)
    guard !Task.isCancelled else { return }
    failed = result == nil
    if let result { inventory = result; lastRead = Date() }
  }
}
