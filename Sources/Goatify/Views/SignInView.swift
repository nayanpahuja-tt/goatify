import AppKit
import SwiftUI

@MainActor @Observable
final class SignIn {
  enum Screen { case setup, paste }

  private let auth: Auth
  var screen = Screen.setup
  var error: String?
  var clientId = ""
  var pasted = ""
  var copied = false
  var busy = false
  @ObservationIgnored private var attempt: LoginAttempt?
  @ObservationIgnored var onSignedIn: () -> Void = {}

  init(auth: Auth) {
    self.auth = auth
    clientId = auth.clientId
  }

  var expiredMessage: String? { auth.expiredMessage }

  func start() {
    let id = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
    guard id.wholeMatch(of: PKCE.clientIdPattern) != nil else {
      error = "A client ID is 32 letters and numbers. Copy it from your app's page in the dashboard."
      return
    }
    error = nil
    let attempt = PKCE.newAttempt(clientId: id)
    self.attempt = attempt
    pasted = ""
    screen = .paste
    if !NSWorkspace.shared.open(attempt.url) { error = "Could not open the browser. Press esc and try again." }
  }

  func finish() {
    guard let attempt, !busy else { return }
    switch PKCE.read(pasted, expectedState: attempt.state) {
    case .error(let message):
      error = message
    case .code(let code):
      busy = true
      Task {
        defer { busy = false }
        do {
          try await auth.finishLogin(attempt, code: code)
          self.attempt = nil
          error = nil
          screen = .setup
          onSignedIn()
        } catch {
          self.attempt = nil
          screen = .setup
          self.error = "Spotify refused the login: \(error.localizedDescription). Press enter to sign in again."
        }
      }
    }
  }

  func cancel() {
    attempt = nil
    error = nil
    screen = .setup
  }

  func copyRedirect() {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(redirectURI, forType: .string)
    copied = true
    Task {
      try? await Task.sleep(for: .seconds(2))
      copied = false
    }
  }
}

struct SignInView: View {
  @Bindable var signIn: SignIn
  @FocusState private var focused: Bool

  private let steps: [(String, String?)] = [
    ("Open the Spotify developer dashboard and log in.", "dashboard"),
    ("Click Create app. The name and description can be anything.", nil),
    ("Set the redirect URI to exactly this:", "redirect"),
    ("Tick Web API, then save.", nil),
    ("Copy the Client ID and paste it below.", nil),
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("First run").font(.system(size: 11.5)).foregroundStyle(Theme.faint)
      Text("Connect Spotify").font(.system(size: 20, weight: .bold))
      if signIn.screen == .setup { setup } else { paste }
      if let error = signIn.error ?? signIn.expiredMessage {
        Text(error).font(.system(size: 12)).foregroundStyle(Theme.error).textSelection(.enabled)
      }
      Spacer()
    }
    .padding(28)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .onAppear { focused = true }
    .onChange(of: signIn.screen) { focused = true }
  }

  private var setup: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Spotify needs a free developer app of your own, and a Premium account. This is a one-time setup. Soloist plays the music on this Mac.")
        .font(.system(size: 12.5)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
      VStack(alignment: .leading, spacing: 7) {
        ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(index + 1)").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.green).frame(width: 14)
            Text(step.0).font(.system(size: 12.5))
            if step.1 == "dashboard" {
              Button("developer.spotify.com/dashboard") { NSWorkspace.shared.open(dashboardURL) }
                .buttonStyle(.link).font(.system(size: 12.5))
            } else if step.1 == "redirect" {
              Button { signIn.copyRedirect() } label: {
                Text(redirectURI).font(.system(size: 12, design: .monospaced))
                  .padding(.horizontal, 6).padding(.vertical, 1)
                  .background(RoundedRectangle(cornerRadius: 4).fill(Theme.raised))
              }
              .buttonStyle(.plain)
              Text(signIn.copied ? "Copied" : "click to copy").font(.system(size: 11)).foregroundStyle(signIn.copied ? Theme.autoplay : Theme.dim)
            }
          }
        }
      }
      field("Client ID", text: $signIn.clientId) { signIn.start() }
      primary("Open Spotify sign-in") { signIn.start() }
    }
  }

  private var paste: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Sign-in opened in your browser. After approving, paste the address it lands on here. The page fails to load; that is expected.")
        .font(.system(size: 12.5)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
      Text("It starts with \(redirectURI)?code=. The bare code works too.").font(.system(size: 12)).foregroundStyle(Theme.muted)
      field("http://127.0.0.1:43821/callback?code=…", text: $signIn.pasted) { signIn.finish() }
      HStack(spacing: 10) {
        primary(signIn.busy ? "Signing in…" : "Finish sign-in") { signIn.finish() }
        Button("Back") { signIn.cancel() }.buttonStyle(.plain).font(.system(size: 13)).foregroundStyle(Theme.secondary)
      }
    }
  }

  private func field(_ prompt: String, text: Binding<String>, submit: @escaping () -> Void) -> some View {
    TextField(prompt, text: text)
      .textFieldStyle(.plain)
      .font(.system(size: 13))
      .focused($focused)
      .onSubmit(submit)
      .padding(.horizontal, 10)
      .frame(width: 440, height: 36)
      .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.25)))
      .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.white.opacity(0.14)))
  }

  private func primary(_ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(white: 0.04))
        .padding(.horizontal, 18).frame(height: 36)
        .background(Capsule().fill(Theme.green))
    }
    .buttonStyle(.plain)
  }
}
