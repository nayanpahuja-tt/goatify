import AppKit
import SwiftUI

@MainActor
final class StatusItem: NSObject, NSPopoverDelegate {
  private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  private let popover = NSPopover()
  private let player: Player
  private let preferences: Preferences
  var onVisibilityChange: () -> Void = {}
  private let titleLimit = 24

  init(player: Player, preferences: Preferences, content: some View) {
    self.player = player
    self.preferences = preferences
    super.init()
    let image = NSImage(systemSymbolName: "music.note", accessibilityDescription: "Goatify")
    image?.isTemplate = true
    item.button?.image = image
    item.button?.imagePosition = .imageLeading
    item.button?.target = self
    item.button?.action = #selector(toggle)
    let host = NSHostingController(rootView: content)
    host.sizingOptions = .preferredContentSize
    popover.contentViewController = host
    popover.behavior = .transient
    popover.appearance = NSAppearance(named: .darkAqua)
    popover.delegate = self
  }

  var isShown: Bool { popover.isShown }

  func update() {
    guard let button = item.button else { return }
    guard preferences.showTitle, player.hasPlayed, let track = player.track else {
      button.attributedTitle = NSAttributedString()
      return
    }
    var text = track.artist.isEmpty ? track.title : "\(track.title) · \(track.artist)"
    if text.count > titleLimit { text = String(text.prefix(titleLimit - 1)) + "…" }
    button.attributedTitle = NSAttributedString(string: " " + text, attributes: [
      .font: NSFont.menuBarFont(ofSize: 0),
      .foregroundColor: track.playing ? NSColor.labelColor : NSColor.secondaryLabelColor,
    ])
  }

  @objc private func toggle() {
    if popover.isShown { close(); return }
    guard let button = item.button else { return }
    NSApp.activate()
    popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    onVisibilityChange()
  }

  func close() {
    popover.performClose(nil)
  }

  func popoverDidClose(_ notification: Notification) {
    onVisibilityChange()
  }
}
