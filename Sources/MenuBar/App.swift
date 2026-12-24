import SwiftUI

private final class LabelView: NSHostingView<BarLabel> {
  // Let the status item button receive clicks anywhere on the SwiftUI label.
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

@main @MainActor
final class MenuApp: NSObject, NSApplicationDelegate {
  private let model = MenuModel()
  private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  private let popover = NSPopover()
  private let label = LabelView(rootView: BarLabel(counters: [], phase: .setup))

  static func main() {
    let app = NSApplication.shared
    AppIdentity.migratePreferences()
    let delegate = MenuApp()
    app.setActivationPolicy(.accessory)
    app.delegate = delegate

    withExtendedLifetime(delegate) { app.run() }
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    guard let button = item.button else { return }

    button.target = self
    button.action = #selector(toggle)
    label.translatesAutoresizingMaskIntoConstraints = false
    button.addSubview(label)
    NSLayoutConstraint.activate([
      label.centerXAnchor.constraint(equalTo: button.centerXAnchor),
      label.centerYAnchor.constraint(equalTo: button.centerYAnchor),
    ])

    let controller = NSHostingController(rootView: Panel(model: model))
    controller.sizingOptions = [.preferredContentSize]
    popover.contentViewController = controller
    popover.behavior = .transient

    model.dismiss = { [weak self] in self?.popover.performClose(nil) }
    model.updateBar = { [weak self] in self?.refresh() }
    refresh()
    model.restore()

    if model.phase == .setup {
      Task { self.show() }
    }
  }

  private func refresh() {
    label.rootView = BarLabel(counters: model.overview.counters, phase: model.phase)
    item.length = label.fittingSize.width + 14
    item.button?.toolTip = model.summary
    item.button?.setAccessibilityLabel(
      "Thread Status, unofficial app for T3 Code, \(model.summary)")
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    show()
    return true
  }

  private func show() {
    guard let button = item.button, !popover.isShown else { return }
    if let view = popover.contentViewController?.view {
      popover.contentSize = view.fittingSize
    }

    NSApp.activate()
    popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    popover.contentViewController?.view.window?.makeFirstResponder(nil)
  }

  @objc private func toggle() {
    if popover.isShown {
      popover.performClose(nil)
    } else {
      show()
    }
  }
}
