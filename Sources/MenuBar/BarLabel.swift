import SwiftUI

struct BarLabel: View {
  let counters: [Counter]
  let phase: MenuModel.Phase

  var body: some View {
    HStack(spacing: 9) {
      if counters.isEmpty {
        HStack(spacing: 4) {
          Text("T3").fontWeight(.semibold)
          switch phase {
          case .online, .setup: EmptyView()
          case .connecting: Image(systemName: "ellipsis")
          case .reconnecting: Image(systemName: "bolt.slash")
          case .error: StatusSymbol(badge: .limited)
          }
        }
      }

      ForEach(counters, id: \.badge) { item in
        HStack(spacing: 3) {
          StatusSymbol(badge: item.badge).font(.system(size: 13, weight: .semibold))
          Text("\(item.count)").monospacedDigit()
        }
      }
    }
    .font(.system(size: 13, weight: .medium))
    .fixedSize()
  }
}
