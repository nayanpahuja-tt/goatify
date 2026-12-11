import AppKit
import Carbon.HIToolbox
import SwiftUI

@main
@MainActor
final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate {
  private let preferences = Preferences()
  private let auth = Auth()
  private let api: SpotifyAPI
  private let player: Player
  private let launcher: Launcher
  private let signIn: SignIn
  private let trace = SoloistTrace()
  private let mediaKeys: MediaKeys
  private let hotkey = Hotkey()
  private var panel: LauncherPanel!
  private var statusItem: StatusItem!
  private var settingsWindow: NSWindow?
  private var previousApp: NSRunningApplication?

  static func main() {
    let app = NSApplication.shared
    let controller = AppController()
    app.delegate = controller
    app.setActivationPolicy(.accessory)
    app.run()
  }

  override init() {
    api = SpotifyAPI(auth: auth)
    player = Player(api: api)
    launcher = Launcher(api: api, player: player, auth: auth)
    signIn = SignIn(auth: auth)
    mediaKeys = MediaKeys(preferences: preferences)
    super.init()
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    installMainMenu()
    let preferences = preferences
    panel = LauncherPanel(content: LauncherView(launcher: launcher, signIn: signIn, hotkeyLabel: { preferences.hotkeyLabel }))
    panel.delegate = self
    statusItem = StatusItem(player: player, preferences: preferences, content: MiniPlayerView(
      player: player,
      preferences: preferences,
      openLauncher: { [unowned self] in statusItem.close(); showLauncher() },
      openSettings: { [unowned self] in openSettings() },
      quit: { NSApp.terminate(nil) }))
    statusItem.onVisibilityChange = { [unowned self] in updateVisibility() }
    observe { [unowned self] in statusItem.update() }

    launcher.hide = { [unowned self] returnFocus in hideLauncher(returnFocus: returnFocus) }
    launcher.openSettings = { [unowned self] in openSettings() }
    signIn.onSignedIn = { [unowned self] in
      player.read()
      launcher.shown()
    }
    player.onTrackChanged = { [unowned self] in reloadQueueIfShown() }

    trace.onPlayback = { [unowned self] event in
      mediaKeys.show(event)
      player.applySoloist(event, deviceName: launcher.deviceName)
    }
    trace.onQueueChanged = { [unowned self] in reloadQueueIfShown() }
    trace.onConnection = { [unowned self] connected in
      if player.soloistConnected != connected { player.soloistConnected = connected }
      if !connected { mediaKeys.soloistStopped() }
    }
    trace.onDeviceName = { [unowned self] name in
      api.soloistDeviceName = name
      launcher.deviceName = name
    }

    Hotkey.onPress = { [unowned self] in toggleLauncher() }
    hotkey.register(keyCode: preferences.hotkeyCode, carbonModifiers: preferences.hotkeyModifiers)
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [unowned self] event in
      let consumed = MainActor.assumeIsolated { handleKey(event) }
      return consumed ? nil : event
    }

    mediaKeys.start()
    trace.start()
    player.start()
  }

  func applicationWillTerminate(_ notification: Notification) {
    trace.stop()
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    showLauncher()
    return false
  }

  private func observe(_ apply: @escaping @MainActor @Sendable () -> Void) {
    withObservationTracking(apply) {
      Task { @MainActor in self.observe(apply) }
    }
  }

  private func handleKey(_ event: NSEvent) -> Bool {
    guard event.window === panel else { return false }
    if auth.signedIn { return launcher.handle(event) }
    guard event.keyCode == kVK_Escape else { return false }
    if signIn.screen == .paste { signIn.cancel() } else { hideLauncher(returnFocus: true) }
    return true
  }

  private func reloadQueueIfShown() {
    if panel.isVisible && launcher.tab == .queue && !launcher.searching { launcher.load(launcher.queueList) }
  }

  private func updateVisibility() {
    let visible = panel.isVisible || statusItem.isShown
    if player.visible != visible { player.visible = visible }
  }

  private func toggleLauncher() {
    if panel.isVisible && panel.isKeyWindow { hideLauncher(returnFocus: true) } else { showLauncher() }
  }

  private func showLauncher() {
    let front = NSWorkspace.shared.frontmostApplication
    if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier { previousApp = front }
    panel.placeOnScreenWithMouse()
    launcher.shown()
    NSApp.activate()
    panel.makeKeyAndOrderFront(nil)
    updateVisibility()
  }

  private func hideLauncher(returnFocus: Bool) {
    guard panel.isVisible else { return }
    panel.orderOut(nil)
    launcher.actionsOpen = false
    updateVisibility()
    guard returnFocus, NSApp.isActive, settingsWindow?.isVisible != true else { return }
    if let previousApp, !previousApp.isTerminated { previousApp.activate() } else { NSApp.hide(nil) }
  }

  func windowDidResignKey(_ notification: Notification) {
    guard (notification.object as? NSWindow) === panel else { return }
    hideLauncher(returnFocus: false)
  }

  @objc private func openSettings() {
    hideLauncher(returnFocus: false)
    statusItem.close()
    if settingsWindow == nil {
      let host = NSHostingController(rootView: SettingsView(preferences: preferences, auth: auth, hotkey: hotkey, signOut: { [unowned self] in launcher.signOut() }))
      let window = NSWindow(contentViewController: host)
      window.title = "Goatify Settings"
      window.styleMask = [.titled, .closable]
      window.isReleasedWhenClosed = false
      window.center()
      settingsWindow = window
    }
    NSApp.activate()
    settingsWindow?.makeKeyAndOrderFront(nil)
  }

  private func installMainMenu() {
    let main = NSMenu()
    let appItem = NSMenuItem()
    let appMenu = NSMenu()
    appMenu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
    appMenu.addItem(.separator())
    appMenu.addItem(withTitle: "Quit Goatify", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = appMenu
    main.addItem(appItem)
    let editItem = NSMenuItem()
    let edit = NSMenu(title: "Edit")
    edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
    edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
    edit.addItem(.separator())
    edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    editItem.submenu = edit
    main.addItem(editItem)
    NSApp.mainMenu = main
  }
}
