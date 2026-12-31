import SwiftUI
import MemBotCore

// Opaque sRGB colors keep the indicators independent of desktop vibrancy and user accent.
enum UsagePalette {
  static func normal(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? Color(red: 0.38, green: 0.90, blue: 0.71) : Color(red: 0.00, green: 0.37, blue: 0.29)
  }

  static func warning(_ scheme: ColorScheme) -> Color {
    scheme == .light ? Color(red: 0.53, green: 0.25, blue: 0) : Color(red: 0.98, green: 0.73, blue: 0.32)
  }

  static func memory(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? Color(red: 0.45, green: 0.77, blue: 1) : Color(red: 0.05, green: 0.30, blue: 0.66)
  }
}

struct UsageBar: View {
  @Environment(\.colorScheme) private var scheme
  let percent: Double
  let level: UsageLevel

  private var color: Color {
    switch level {
    case .ok: UsagePalette.normal(scheme)
    case .warn: UsagePalette.warning(scheme)
    case .crit: scheme == .light ? Color(red: 0.73, green: 0.10, blue: 0.15) : Color(red: 0xe5 / 255, green: 0x48 / 255, blue: 0x4d / 255)
    }
  }

  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule().fill(Color(white: scheme == .dark ? 0.23 : 0.88))
        Capsule().fill(color).frame(width: geo.size.width * min(max(percent, 0), 100) / 100)
      }
    }
    .frame(height: 6)
  }
}
