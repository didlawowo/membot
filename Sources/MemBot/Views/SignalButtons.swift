import SwiftUI
import MemBotCore

struct SignalButtons: View {
  @Environment(AppModel.self) private var model
  let key: ProcessKey
  let name: String
  let canSignal: Bool
  let compact: Bool
  @State private var confirmKill = false

  var body: some View {
    VStack(alignment: .trailing, spacing: 2) {
      HStack(spacing: 4) {
        Button(compact ? "Arrêter" : "Demander l’arrêt") { model.send(SIGTERM, to: key) }
        Button(compact ? "Forcer" : "Forcer l’arrêt") { confirmKill = true }
          .tint(.red)
      }
      .controlSize(.small)
      .disabled(!canSignal)
      .help(canSignal ? "" : "Vous pouvez arrêter uniquement vos propres processus.")
      if let msg = model.signalMessages[key] {
        Text(msg).font(.caption2).foregroundStyle(.secondary)
      }
    }
    .confirmationDialog("Forcer l’arrêt de \(name) (pid \(key.pid))?", isPresented: $confirmKill) {
      Button("Forcer", role: .destructive) { model.send(SIGKILL, to: key) }
    }
  }
}
