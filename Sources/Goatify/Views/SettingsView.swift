import AppKit
import Carbon.HIToolbox
import SwiftUI

struct SettingsView: View {
  @Bindable var preferences: Preferences
  let auth: Auth
  let hotkey: Hotkey
  let signOut: () -> Void
  @ViewState private var recording = false
  @ViewState private var monitor: Any?
  @ViewState private var hotkeyError: String?

  var body: some View {
    Form {
      Section("Launcher") {
        LabeledContent("Open the launcher") {
          Button(recording ? "Type a shortcut…" : preferences.hotkeyLabel) { recording ? stopRecording() : startRecording() }
        }
        if let hotkeyError {
          Text(hotkeyError).font(.caption).foregroundStyle(.red)
        }
      }
      Section("Menu bar") {
        Toggle("Show the playing title next to the icon", isOn: $preferences.showTitle)
      }
      Section("Soloist") {
        Toggle("Pause Soloist while another app plays sound", isOn: $preferences.pauseForOtherAudio)
      }
      Section("Spotify") {
        LabeledContent(auth.signedIn ? "Signed in" : "Signed out") {
          if auth.signedIn {
            Button("Sign out", action: signOut)
          } else {
            Text("Open the launcher to sign in").foregroundStyle(.secondary)
          }
        }
      }
    }
    .formStyle(.grouped)
    .frame(width: 440)
    .fixedSize()
    .onDisappear { stopRecording() }
  }

  private func startRecording() {
    hotkey.unregister()
    hotkeyError = nil
    recording = true
    monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      if event.keyCode == kVK_Escape {
        stopRecording()
        return nil
      }
      let modifiers = Hotkey.carbonModifiers(event.modifierFlags)
      guard modifiers & (cmdKey | optionKey | controlKey) != 0 else {
        hotkeyError = "Hold ⌘, ⌥ or ⌃ with the key."
        return nil
      }
      if hotkey.register(keyCode: Int(event.keyCode), carbonModifiers: modifiers) {
        preferences.hotkeyCode = Int(event.keyCode)
        preferences.hotkeyModifiers = modifiers
        preferences.hotkeyLabel = Hotkey.label(event)
      } else {
        hotkeyError = "Another app already uses \(Hotkey.label(event))."
      }
      stopRecording()
      return nil
    }
  }

  private func stopRecording() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    monitor = nil
    recording = false
    hotkey.register(keyCode: preferences.hotkeyCode, carbonModifiers: preferences.hotkeyModifiers)
  }
}
