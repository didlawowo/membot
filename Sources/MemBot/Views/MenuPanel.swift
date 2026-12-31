import SwiftUI
import AppKit
import MemBotCore
import MemBotSystem

struct MenuPanel: View {
  @Environment(AppModel.self) private var model
  @Environment(\.openWindow) private var openWindow
  @State private var expanded = Set<Int32>()
  /// Candidate order from when the panel opened, so a one-click Term never hits a row that moved.
  @State private var order: [ProcessKey] = []

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      if let state = model.state {
        content(state)
      } else {
        Text("Collecte en cours…").foregroundStyle(.secondary)
      }
      Divider().padding(.top, 4)
      HStack {
        Button("Ouvrir MemBot…") { openMain() }
        Spacer()
        SettingsLink { Text("Réglages…") }
        Button("Quitter MemBot") { NSApp.terminate(nil) }
      }.buttonStyle(.plain).foregroundStyle(.primary)
    }
    .font(.system(size: 12))
    .padding(.horizontal, 14).padding(.vertical, 12)
    .frame(width: 380)
    .background(Color(nsColor: .windowBackgroundColor).ignoresSafeArea())
    .onAppear {
      model.visibleSurfaces += 1
      order = candidateKeys
    }
    .onChange(of: candidateKeys) { order = stable(model.state?.evaluation.candidates ?? []).map(\.key) }
    .onDisappear { model.visibleSurfaces = max(0, model.visibleSurfaces - 1) }
  }

  private var candidateKeys: [ProcessKey] { model.state?.evaluation.candidates.map(\.key) ?? [] }

  /// Known keys keep their place (ended ones drop out); new keys go at the end.
  private func stable(_ cs: [Candidate]) -> [Candidate] {
    let byKey = Dictionary(cs.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
    let known = Set(order)
    return order.compactMap { byKey[$0] } + cs.filter { !known.contains($0.key) }
  }

  private func openMain() {
    openWindow(id: "main")
    NSApp.activate()
  }

  private func row(_ left: some View, _ right: String) -> some View {
    HStack { left; Spacer(); Text(right).monospacedDigit() }
  }

  private func header(_ s: String) -> some View {
    Text(s).font(.system(size: 11, weight: .semibold)).foregroundStyle(.primary).padding(.top, 8)
  }

  @ViewBuilder private func content(_ state: MonitorState) -> some View {
    let sys = state.snapshot.system
    let memPct = sys.memTotal == 0 ? 0 : Double(sys.memUsed) / Double(sys.memTotal) * 100
    let s = model.settings
    row(Text("Mémoire"), memoryLine(sys))
    UsageBar(percent: memPct, level: usageLevel(memPct, warnAt: s.warnPercent, critAt: s.critPercent))
    row(Text("CPU"), "\(Int(sys.cpuPercent.rounded()))%").padding(.top, 4)
    UsageBar(percent: sys.cpuPercent, level: usageLevel(sys.cpuPercent, warnAt: s.warnPercent, critAt: s.critPercent))

    Button {
      model.search = ""
      model.filter = .mcp
      openMain()
    } label: {
      row(Label("Gérer les relais MCP", systemImage: "cable.connector"), String(model.relays.count))
        .padding(.vertical, 5).contentShape(Rectangle())
    }.buttonStyle(MenuShortcut())
    Button {
      model.search = ""
      model.filter = .vscode
      openMain()
    } label: {
      Label("Mémoire par fenêtre VS Code", systemImage: "macwindow.on.rectangle")
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 5)
    }.buttonStyle(MenuShortcut())
    header("MÉMOIRE PAR GROUPE")
    ForEach(state.groups.prefix(6)) { g in
      let open = expanded.contains(g.id)
      Button {
        if open { expanded.remove(g.id) } else { expanded.insert(g.id) }
      } label: {
        row(Text("\(open ? "▾" : "▸") \(g.name) \(Text("· \(g.node.descendantCount)").foregroundStyle(.secondary))"),
            formatBytes(g.node.totalFootprint))
          .contentShape(Rectangle())
      }.buttonStyle(.plain)
      if open {
        ForEach(g.node.children) { c in
          row(Text(c.sample?.name ?? "pid \(c.pid)"), formatBytes(c.totalFootprint))
            .padding(.leading, 16).foregroundStyle(.secondary)
        }
      }
    }

    let ev = state.evaluation
    header("À EXAMINER · \(ev.candidates.count)")
    if let w = ev.warmup {
      Text("Observation · \(Int(w.elapsed / 60)) sur \(Int(w.needed / 60)) min").foregroundStyle(.secondary)
    }
    ForEach(stable(ev.candidates).prefix(5)) { c in
      VStack(alignment: .leading, spacing: 2) {
        row(Text("\(c.name) (pid \(c.key.pid))"), formatBytes(c.totalFootprint))
        HStack {
          Text(c.shortReason).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
          Spacer()
          SignalButtons(key: c.key, name: c.name,
                        canSignal: state.snapshot.processes[c.key.pid].map { $0.key == c.key && model.canSignal($0) } ?? false,
                        compact: true)
        }
      }
      .padding(.horizontal, 8).padding(.vertical, 6)
      .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
    }
    if ev.candidates.count > 5 {
      Button("+ \(ev.candidates.count - 5) autres") { model.filter = .candidates; openMain() }
        .buttonStyle(.plain).foregroundStyle(.secondary)
    }
  }
}

private struct MenuShortcut: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack {
      configuration.label
      Image(systemName: "chevron.right").font(.caption)
    }
    .font(.system(size: 13, weight: .semibold))
    .foregroundStyle(.primary)
    .padding(.horizontal, 10)
    .padding(.vertical, 3)
    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor)))
    .contentShape(Rectangle())
    .opacity(configuration.isPressed ? 0.75 : 1)
  }
}
