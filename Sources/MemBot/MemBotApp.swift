import SwiftUI

@main
struct MemBotApp: App {
  @State private var model: AppModel

  init() {
    NSApplication.shared.setActivationPolicy(.accessory)
    let m = AppModel()
    _model = State(initialValue: m)
    m.start()
  }

  private var gauge: some View {
    let system = model.state?.snapshot.system
    let used = Double(system?.memUsed ?? 0) / max(1, Double(system?.memTotal ?? 0))
    let level = used < 0.17 ? 0 : used < 0.42 ? 33 : used < 0.59 ? 50 : used < 0.84 ? 67 : 100
    let label = system == nil ? "MemBot" : "MemBot · mémoire utilisée " + used.formatted(.percent.precision(.fractionLength(0)))
    return Image(systemName: "gauge.with.dots.needle.\(level)percent")
      .symbolRenderingMode(.monochrome)
      .accessibilityLabel(label)
      .help(label)
  }

  var body: some Scene {
    MenuBarExtra { MenuPanel().environment(model) } label: { gauge }
      .menuBarExtraStyle(.window)
    Window("MemBot", id: "main") { MainWindow().environment(model) }
      .defaultSize(width: 1500, height: 900)
    Settings { SettingsView().environment(model) }
  }
}
