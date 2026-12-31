import SwiftUI
import MemBotCore
import MemBotSystem

struct MCPPanel: View {
  @Environment(\.colorScheme) private var scheme
  let relays: [MCPRelay]
  let now: Date
  let query: String
  @State private var collapsed = Set<String>()
  @State private var solidOnly = false
  @State private var externalOnly = false
  @State private var request: [MCPRelay] = []
  @State private var notice = ""
  @State private var running = false

  var body: some View {
    let visible = relays.filter {
      (!solidOnly || $0.server == "SolidCraft") && (!externalOnly || !$0.integrated) && $0.matches(query)
    }
    let eligible = visible.filter { $0.canDisconnect && $0.server == "SolidCraft" }
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label("Relais MCP", systemImage: "network")
          .font(.title2.bold())
        Text("\(visible.count) sur \(relays.count)").foregroundStyle(.secondary)
        Spacer()
        Toggle("SolidCraft", isOn: $solidOnly)
        Toggle("Masquer les intégrés", isOn: $externalOnly)
      }
      HStack {
        Text("Chaque ligne représente un processus local. Les connexions TCP sont actualisées toutes les 5 s.")
          .font(.callout).foregroundStyle(.secondary)
        Spacer()
        Button("Déconnecter les SolidCraft externes (\(eligible.count))") { request = eligible }
          .disabled(eligible.isEmpty || running)
          .help("Uniquement les relais externes autorisés dans la liste filtrée")
      }
      if !notice.isEmpty {
        HStack {
          Text(notice)
          Spacer()
          Button("Fermer") { notice = "" }.buttonStyle(.link)
        }
      }
      Divider()
      if visible.isEmpty {
        ContentUnavailableView("Aucun relais visible", systemImage: "magnifyingglass",
          description: Text(relays.isEmpty ? "Aucun serveur MCP local reconnu pour cet utilisateur." : "La recherche ou les filtres masquent les relais."))
      } else {
        List(MCPGroup.groups(visible)) { group in
          DisclosureGroup(isExpanded: Binding(
            get: { !collapsed.contains(group.id) },
            set: { if $0 { collapsed.remove(group.id) } else { collapsed.insert(group.id) } }
          )) {
            ForEach(group.relays) { relay in
              relayRow(relay).padding(.vertical, 7)
            }
          } label: {
            HStack {
              Text(group.id).font(.headline)
              Text("\(group.relays.count) relais").foregroundStyle(.secondary)
              Spacer()
              Text(memoryAmount(group.total, partial: group.partial)).monospacedDigit().bold()
            }.padding(.vertical, 8)
          }
        }.listStyle(.plain)
      }
    }
    .padding(18)
    .alert("Déconnecter les relais sélectionnés ?", isPresented: Binding(
      get: { !request.isEmpty }, set: { if !$0 { request = [] } }
    ), presenting: request) { targets in
      Button("Annuler", role: .cancel) {}
      Button("Déconnecter (\(targets.count))", role: .destructive) {
        running = true
        Task {
          let count = await Task.detached { disconnectRelays(targets) }.value
          notice = "Demandes d’arrêt envoyées : \(count) sur \(targets.count). "
            + (count < targets.count ? "Certains relais ont changé ou sont inaccessibles." : "L’agent peut les relancer.")
          running = false
        }
      }
    } message: { targets in
      let summary = targets.map { "\($0.server) · \($0.project) · \($0.agent) (\($0.id.pid))" }.joined(separator: "\n")
      Text("\(summary)\n\nLes opérations en cours peuvent être interrompues. Les conversations restent ouvertes.")
    }
  }

  private func relayRow(_ relay: MCPRelay) -> some View {
    let age = now.timeIntervalSince1970 - Double(relay.id.startTime) / 1_000_000
    return HStack(spacing: 16) {
      Image(systemName: relay.integrated ? "lock.shield" : "cable.connector")
        .font(.title2).foregroundStyle(relay.integrated ? Color.secondary : UsagePalette.memory(scheme))
        .frame(width: 26)
      VStack(alignment: .leading, spacing: 5) {
        HStack {
          Text(relay.project).font(.headline)
          Text(relay.footprint.map(formatBytes) ?? "—").monospacedDigit().foregroundStyle(.secondary)
        }
        Text(relay.directory.map(tilde) ?? "Chemin indisponible")
          .font(.caption).foregroundStyle(.secondary).truncationMode(.middle)
      }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        .help(relay.directory ?? "Chemin indisponible")
      VStack(alignment: .leading, spacing: 5) {
        HStack(spacing: 5) {
          Text(relay.agent).fontWeight(.medium)
          if let parent = relay.parent {
            Text("n° " + String(parent.pid)).font(.caption).foregroundStyle(.secondary)
          }
        }.lineLimit(1)
        Text("PID \(String(relay.id.pid)) · \(age < 60 ? "< 1 min" : formatDuration(age))")
          .font(.caption).foregroundStyle(.secondary)
      }.frame(width: 154, alignment: .leading)
        .help(relay.parent.map { "Processus parent \($0.pid)" } ?? "Parent inconnu")
      VStack(alignment: .leading, spacing: 5) {
        if let sockets = relay.connections {
          let ports = Set(sockets.compactMap(\.remotePort)).sorted().map(String.init).joined(separator: ", ")
          Text(sockets.isEmpty ? "Aucun lien TCP" : sockets.count == 1 ? "1 lien TCP" : "\(sockets.count) liens TCP")
          Text(ports.isEmpty ? " " : "Port(s) \(ports)").font(.caption).foregroundStyle(.secondary)
            .lineLimit(1).help(ports)
        } else { Text("TCP inconnu").foregroundStyle(.secondary) }
      }.frame(width: 146, alignment: .leading)
      Group {
        if relay.canDisconnect {
          Button("Déconnecter") { request = [relay] }.disabled(running)
        } else {
          Text(relay.integrated ? "Protégé" : "Lecture seule").foregroundStyle(.secondary)
            .help("Seuls les relais directs identifiés avec certitude peuvent être arrêtés.")
        }
      }.frame(width: 118)
    }
  }
}
