import SwiftUI

extension Badge {
  func tint(_ scheme: ColorScheme) -> Color {
    let value = rgb(dark: scheme == .dark)
    return Color(
      .sRGB, red: Double(value >> 16) / 255,
      green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
  }
}

struct StatusSymbol: View {
  let badge: Badge
  @Environment(\.colorScheme) var scheme

  var body: some View {
    Image(systemName: badge.symbol)
      .symbolRenderingMode(.monochrome)
      .foregroundStyle(badge.tint(scheme))
      .accessibilityHidden(true)
  }
}
