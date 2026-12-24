import SwiftUI

private final class LabelView: NSHostingView<BarLabel> {
  // Let the status item button receive clicks anywhere on the SwiftUI label.
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

@main @MainActor
final class MenuApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
  private let model = MenuModel()
  private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  private let label = LabelView(rootView: BarLabel(counters: [], phase: .setup))
  private let popup = PopupWindow()
  private var clickMonitors: [Any] = []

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
    button.toolTip = AppIdentity.name
    label.translatesAutoresizingMaskIntoConstraints = false
    button.addSubview(label)
    NSLayoutConstraint.activate([
      label.centerXAnchor.constraint(equalTo: button.centerXAnchor),
      label.centerYAnchor.constraint(equalTo: button.centerYAnchor),
    ])

    let controller = PopupController(model: model)
    controller.resize = { [weak self] size in
      guard let self, self.popup.isVisible else { return }
      self.positionPopup(size: size)
    }
    popup.contentViewController = controller
    popup.delegate = self

    model.dismiss = { [weak self] in self?.dismiss() }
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
    item.button?.setAccessibilityLabel(
      "Thread Status, unofficial app for T3 Code, \(model.summary)")
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    show()
    return true
  }

  func applicationDidResignActive(_ notification: Notification) {
    dismiss()
  }

  private func monitorOutsideClicks() {
    let mouseDown: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    if let global = NSEvent.addGlobalMonitorForEvents(
      matching: mouseDown,
      handler: { [weak self] _ in
        self?.dismiss()
      })
    {
      clickMonitors.append(global)
    }
    if let local = NSEvent.addLocalMonitorForEvents(
      matching: mouseDown,
      handler: { [weak self] event in
        guard let self, event.window !== self.popup else { return event }
        if event.type == .leftMouseDown, event.window === self.item.button?.window {
          return event
        }
        self.dismiss()
        return event
      })
    {
      clickMonitors.append(local)
    }
  }

  func windowWillClose(_ notification: Notification) {
    clickMonitors.forEach(NSEvent.removeMonitor)
    clickMonitors.removeAll()
  }

  @discardableResult
  private func positionPopup(size: NSSize) -> Bool {
    guard let button = item.button, let window = button.window, let screen = window.screen else {
      return false
    }
    let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
    let available = screen.visibleFrame
    let alignedX =
      anchor.minX + size.width <= available.maxX
      ? anchor.minX : anchor.maxX - size.width
    let x = max(available.minX, min(alignedX, available.maxX - size.width))
    let top = min(anchor.minY, available.maxY)
    popup.setFrame(
      NSRect(x: x, y: top - size.height, width: size.width, height: size.height),
      display: popup.isVisible)
    return true
  }

  private func show() {
    guard !popup.isVisible, let controller = popup.contentViewController as? PopupController,
      positionPopup(size: controller.fittingSize)
    else { return }
    NSApp.activate()
    popup.makeKeyAndOrderFront(nil)
    popup.makeFirstResponder(nil)
    monitorOutsideClicks()
  }

  private func dismiss() {
    if popup.isVisible { popup.close() }
  }

  @objc private func toggle() {
    if popup.isVisible {
      dismiss()
    } else {
      show()
    }
  }
}
