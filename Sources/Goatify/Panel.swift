import AppKit
import SwiftUI

final class LauncherPanel: NSPanel {
  static let size = NSSize(width: 720, height: 504)
  private static let cornerRadius: CGFloat = 14
  // Fraction of the visible screen height left above the launcher.
  private static let topOffset: CGFloat = 0.16

  init<Content: View>(content: Content) {
    super.init(contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.borderless, .fullSizeContentView], backing: .buffered, defer: false)
    isFloatingPanel = true
    level = .floating
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    backgroundColor = .clear
    isOpaque = false
    hasShadow = true
    hidesOnDeactivate = false
    isMovable = false
    appearance = NSAppearance(named: .darkAqua)

    let blur = NSVisualEffectView(frame: NSRect(origin: .zero, size: Self.size))
    blur.material = .hudWindow
    blur.blendingMode = .behindWindow
    blur.state = .active
    blur.maskImage = Self.roundedMask(Self.cornerRadius)
    let host = NSHostingView(rootView: content)
    host.frame = blur.bounds
    host.autoresizingMask = [.width, .height]
    blur.addSubview(host)
    contentView = blur
  }

  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }

  func placeOnScreenWithMouse() {
    let mouse = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]
    let visible = screen.visibleFrame
    let top = visible.maxY - visible.height * Self.topOffset
    setFrameOrigin(NSPoint(x: visible.midX - Self.size.width / 2, y: max(visible.minY, top - Self.size.height)))
  }

  private static func roundedMask(_ radius: CGFloat) -> NSImage {
    let side = radius * 2 + 1
    let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
      NSColor.black.setFill()
      NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
      return true
    }
    image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
    image.resizingMode = .stretch
    return image
  }
}
