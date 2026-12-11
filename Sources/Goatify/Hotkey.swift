import AppKit
import Carbon.HIToolbox
import Observation

@MainActor
final class Hotkey {
  static var onPress: () -> Void = {}
  private static let signature: OSType = 0x534C_4C4E
  private var ref: EventHotKeyRef?

  init() {
    var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
      DispatchQueue.main.async { MainActor.assumeIsolated { Hotkey.onPress() } }
      return noErr
    }, 1, &spec, nil, nil)
  }

  @discardableResult
  func register(keyCode: Int, carbonModifiers: Int) -> Bool {
    unregister()
    let status = RegisterEventHotKey(UInt32(keyCode), UInt32(carbonModifiers), EventHotKeyID(signature: Self.signature, id: 1), GetApplicationEventTarget(), 0, &ref)
    return status == noErr
  }

  func unregister() {
    if let ref { UnregisterEventHotKey(ref) }
    ref = nil
  }

  static func carbonModifiers(_ flags: NSEvent.ModifierFlags) -> Int {
    var carbon = 0
    if flags.contains(.command) { carbon |= cmdKey }
    if flags.contains(.option) { carbon |= optionKey }
    if flags.contains(.control) { carbon |= controlKey }
    if flags.contains(.shift) { carbon |= shiftKey }
    return carbon
  }

  static func label(_ event: NSEvent) -> String {
    let flags = event.modifierFlags
    let modifiers = [(NSEvent.ModifierFlags.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
      .filter { flags.contains($0.0) }.map(\.1).joined()
    let names = [kVK_Space: "Space", kVK_Return: "↵", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_LeftArrow: "←", kVK_RightArrow: "→"]
    let key = names[Int(event.keyCode)] ?? (event.charactersIgnoringModifiers ?? "?").uppercased()
    return "\(modifiers) \(key)"
  }
}

@MainActor @Observable
final class Preferences {
  private let defaults = UserDefaults.standard

  var showTitle: Bool { didSet { defaults.set(showTitle, forKey: "showTitle") } }
  var pauseForOtherAudio: Bool { didSet { defaults.set(pauseForOtherAudio, forKey: "pauseForOtherAudio") } }
  var hotkeyCode: Int { didSet { defaults.set(hotkeyCode, forKey: "hotkeyCode") } }
  var hotkeyModifiers: Int { didSet { defaults.set(hotkeyModifiers, forKey: "hotkeyModifiers") } }
  var hotkeyLabel: String { didSet { defaults.set(hotkeyLabel, forKey: "hotkeyLabel") } }

  init() {
    defaults.register(defaults: [
      "showTitle": true, "pauseForOtherAudio": true,
      "hotkeyCode": kVK_ANSI_M, "hotkeyModifiers": optionKey, "hotkeyLabel": "⌥ M",
    ])
    showTitle = defaults.bool(forKey: "showTitle")
    pauseForOtherAudio = defaults.bool(forKey: "pauseForOtherAudio")
    hotkeyCode = defaults.integer(forKey: "hotkeyCode")
    hotkeyModifiers = defaults.integer(forKey: "hotkeyModifiers")
    hotkeyLabel = defaults.string(forKey: "hotkeyLabel") ?? "⌥ M"
  }
}
