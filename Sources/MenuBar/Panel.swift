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

private struct MenuButton<Content: View>: View {
  let action: () -> Void
  @ViewBuilder var content: () -> Content
  @State private var hover = false

  var body: some View {
    Button(action: action) {
      content()
        .padding(.horizontal, 9)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .background(.primary.opacity(hover ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 7))
    .onHover { hover = $0 }
  }
}

private struct ThreadButton: View {
  static let height: CGFloat = 44

  let row: Row
  let showsStatus: Bool
  let open: () -> Void
  @Environment(\.colorScheme) var scheme

  var body: some View {
    MenuButton(action: open) {
      HStack(spacing: 10) {
        StatusSymbol(badge: row.status)
          .font(.system(size: 15, weight: .medium))
          .frame(width: 18)
        VStack(alignment: .leading, spacing: 2) {
          Text(row.title)
          Text(row.project).font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .truncationMode(.tail)
        .frame(maxWidth: .infinity, alignment: .leading)
        if showsStatus {
          Text(row.status.rawValue)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(row.status.tint(scheme))
            .fixedSize()
        }
      }
      .frame(height: Self.height)
    }
    .help("\(row.title) · \(row.project) · \(row.status.rawValue)")
    .accessibilityLabel("\(row.title), \(row.project), \(row.status.rawValue)")
  }
}

private struct AboutIcon: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      row(.approval, width: 25)
      row(.input, width: 19)
      row(.done, width: 23)
    }
    .frame(width: 64, height: 64)
    .background(.black, in: RoundedRectangle(cornerRadius: 16))
  }

  private func row(_ badge: Badge, width: CGFloat) -> some View {
    HStack(spacing: 5) {
      Circle().fill(badge.tint(.dark)).frame(width: 8, height: 8)
      Capsule().fill(.white).frame(width: width, height: 4)
    }
  }
}

struct Panel: View {
  @ObservedObject var model: MenuModel

  func showAbout() {
    model.dismiss()
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    let credits = NSAttributedString(
      string: """
        T3 Tools, Inc. is not affiliated with this project and does not endorse or maintain it.
        """,
      attributes: [
        .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
        .foregroundColor: NSColor.labelColor,
        .paragraphStyle: paragraph,
      ])
    var options: [NSApplication.AboutPanelOptionKey: Any] = [
      .applicationName: AppIdentity.name,
      .credits: credits,
    ]
    let renderer = ImageRenderer(content: AboutIcon())
    renderer.scale = 2
    options[.applicationIcon] = renderer.nsImage
    NSApp.activate()
    NSApp.orderFrontStandardAboutPanel(options: options)
  }

  private var gear: some View {
    Menu {
      Button("About Thread Status", action: showAbout)
      if model.hasSession {
        Button("Disconnect") { model.disconnect() }
      }
      Button("Quit Thread Status") { NSApp.terminate(nil) }.keyboardShortcut("q")
    } label: {
      Image(systemName: "gearshape").font(.system(size: 15))
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.hidden)
    .fixedSize()
    .accessibilityLabel("Settings")
    .help("Settings")
  }

  @Environment(\.colorScheme) private var scheme

  private var caughtUp: some View {
    HStack(spacing: 10) {
      Image(systemName: "checkmark.circle.fill")
        .foregroundStyle(Badge.done.tint(scheme))
        .font(.system(size: 16))
        .frame(width: 18)
        .accessibilityHidden(true)
      Text("All caught up").font(.system(size: 14, weight: .semibold))
    }
    .padding(.horizontal, 9)
    .frame(maxWidth: .infinity, alignment: .leading)
    .frame(height: 44)
  }

  private var recent: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("Recently finished")
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.bottom, 4)
      TimelineView(.everyMinute) { context in
        VStack(spacing: 0) {
          ForEach(model.overview.recent, id: \.row.id) { item in
            MenuButton(action: { model.open(item.row) }) {
              HStack(spacing: 10) {
                Image(systemName: "clock.arrow.circlepath")
                  .foregroundStyle(.secondary)
                  .frame(width: 18)
                  .accessibilityHidden(true)
                Text(item.row.title).lineLimit(1)
                Spacer(minLength: 0)
                Text(item.age(at: context.date))
                  .font(.system(size: 12))
                  .foregroundStyle(.secondary)
                  .fixedSize()
              }
              .frame(height: 29)
            }
            .help("\(item.row.title) · \(item.row.project) · \(item.finishedAt.formatted())")
            .accessibilityLabel(
              "\(item.row.title), \(item.row.project), finished \(item.finishedAt.formatted())")
          }
        }
      }
      .padding(.bottom, 8)
    }
  }

  @ViewBuilder private var connection: some View {
    switch model.phase {
    case .online:
      caughtUp
    default:
      connectionPrompt
        .multilineTextAlignment(.center)
        .padding(20)
        .frame(maxWidth: .infinity)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private var connectionPrompt: some View {
    VStack(spacing: 12) {
      if model.phase == .connecting || model.phase == .reconnecting {
        Text(model.phase.message).foregroundStyle(.secondary)
        if model.phase == .reconnecting {
          Button("Disconnect") { model.disconnect() }
        }
      } else {
        if case .error(let reason) = model.phase {
          Text(reason).foregroundStyle(.secondary)
        }
        if model.hasSession {
          Button("Disconnect") { model.disconnect() }
        } else {
          Text("See thread updates in your menu bar").fontWeight(.semibold)
          Text(
            "The local T3 Code CLI creates a read-only session and renews it automatically before it expires."
          )
          .foregroundStyle(.secondary)
          Toggle("Remember in Keychain", isOn: $model.remember)
          Button("Connect to T3 Code") { model.connect() }.buttonStyle(.borderedProminent)
        }
      }
    }
  }

  private var threads: some View {
    let groups = model.overview.groups
    let height = groups.reduce(CGFloat.zero) { total, group in
      total + 38 + CGFloat(group.rows.count) * ThreadButton.height
    }
    let maxHeight: CGFloat = model.overview.recent.isEmpty ? 440 : 350
    return ScrollView {
      LazyVStack(alignment: .leading, spacing: 0) {
        ForEach(groups, id: \.label) { group in
          Text(group.label)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .frame(height: 31)
          // A thread ID alone lets LazyVStack reuse the old badge across sections.
          ForEach(group.rows, id: \.self) { row in
            ThreadButton(row: row, showsStatus: group.showsStatus) { model.open(row) }
          }
          if group.label != groups.last?.label {
            Divider().padding(.horizontal, 8).frame(height: 7, alignment: .bottom)
          } else {
            Color.clear.frame(height: 7)
          }
        }
      }
    }
    .scrollBounceBehavior(.basedOnSize)
    .frame(height: min(maxHeight, height))
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text("Thread Status").font(.system(size: 16, weight: .semibold))
        }
        .accessibilityElement(children: .combine)
        Spacer()
        gear
      }
      .padding(.horizontal, 10)
      .padding(.vertical, 11)

      Divider().padding(.horizontal, 8)
      if let warning = model.warning {
        Text(warning).font(.caption).foregroundStyle(.secondary).padding(8)
      }
      if model.overview.groups.isEmpty {
        connection
      } else {
        threads
      }
      if model.phase == .online, !model.overview.recent.isEmpty {
        if !model.overview.groups.isEmpty {
          Divider().padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
        recent
      }

      Divider().padding(.horizontal, 8)
      MenuButton(action: { model.open() }) {
        HStack {
          Text("Open T3 Code")
          Spacer()
          Image(systemName: "arrow.up.right").font(.system(size: 12, weight: .medium))
        }.frame(height: 33)
      }.padding(.vertical, 5)
    }
    .font(.system(size: 13))
    .padding(.horizontal, 8)
    .frame(width: 340)
    .fixedSize(horizontal: false, vertical: true)
  }
}
