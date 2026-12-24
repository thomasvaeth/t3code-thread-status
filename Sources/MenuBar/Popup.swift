import SwiftUI

final class PopupWindow: NSPanel {
  init() {
    super.init(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
    isReleasedWhenClosed = false
    hidesOnDeactivate = false
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    level = .statusBar
    animationBehavior = .none
    collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
  }

  override var canBecomeKey: Bool { true }

  override func cancelOperation(_ sender: Any?) { close() }
}

final class PopupController: NSViewController {
  private let hosting: NSHostingController<Panel>
  var resize: (NSSize) -> Void = { _ in }

  init(model: MenuModel) {
    hosting = NSHostingController(rootView: Panel(model: model))
    hosting.sizingOptions = [.preferredContentSize]
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { nil }

  override func loadView() {
    let cornerRadius: CGFloat = 16
    let clip = NSView()
    clip.autoresizingMask = [.width, .height]
    clip.wantsLayer = true
    clip.layer?.cornerRadius = cornerRadius
    clip.layer?.cornerCurve = .continuous
    clip.layer?.masksToBounds = true

    addChild(hosting)
    let content = hosting.view
    clip.addSubview(content)
    content.frame = clip.bounds
    content.autoresizingMask = [.width, .height]

    #if compiler(>=6.2)
      if #available(macOS 26.0, *) {
        let glass = NSGlassEffectView()
        glass.style = .regular
        glass.cornerRadius = cornerRadius
        glass.contentView = clip
        clip.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
          clip.leadingAnchor.constraint(equalTo: glass.leadingAnchor),
          clip.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
          clip.topAnchor.constraint(equalTo: glass.topAnchor),
          clip.bottomAnchor.constraint(equalTo: glass.bottomAnchor),
        ])
        let container = NSView()
        glass.frame = container.bounds
        glass.autoresizingMask = [.width, .height]
        container.addSubview(glass)
        view = container
        return
      }
    #endif
    view = menuBackground(content: clip, cornerRadius: cornerRadius)
  }

  private func menuBackground(content: NSView, cornerRadius: CGFloat) -> NSVisualEffectView {
    let maskSide = cornerRadius * 2 + 1
    let mask = NSImage(size: NSSize(width: maskSide, height: maskSide), flipped: false) { rect in
      NSColor.white.setFill()
      NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
      return true
    }
    mask.capInsets = NSEdgeInsets(
      top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius)

    let background = NSVisualEffectView()
    background.material = .menu
    background.blendingMode = .behindWindow
    background.state = .active
    background.maskImage = mask
    content.frame = background.bounds
    content.layer?.cornerCurve = .circular
    background.addSubview(content)
    return background
  }

  var fittingSize: NSSize { hosting.view.fittingSize }

  override func preferredContentSizeDidChange(for viewController: NSViewController) {
    super.preferredContentSizeDidChange(for: viewController)
    resize(viewController.preferredContentSize)
  }
}
