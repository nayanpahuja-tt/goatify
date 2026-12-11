import CryptoKit
import Foundation
import Observation

let redirectURI = "http://127.0.0.1:43821/callback"
let dashboardURL = URL(string: "https://developer.spotify.com/dashboard")!
private let authorizeURL = "https://accounts.spotify.com/authorize"
private let tokenURL = URL(string: "https://accounts.spotify.com/api/token")!
private let scopes = [
  "user-read-playback-state",
  "user-modify-playback-state",
  "user-read-currently-playing",
  "playlist-read-private",
  "playlist-read-collaborative",
  "user-library-read",
]
private let refreshEarlyMs = 60_000.0

struct SavedAuth: Codable, Sendable {
  var client_id: String
  var access_token: String?
  var refresh_token: String?
  var expires_at: Double?
}

struct LoginAttempt: Sendable {
  var clientId: String
  var verifier: String
  var state: String
  var url: URL
}

struct AuthError: LocalizedError {
  var message: String
  var status = 0
  var errorDescription: String? { message }
}

@MainActor @Observable
final class Auth {
  private(set) var saved: SavedAuth?
  var expiredMessage: String?
  @ObservationIgnored private var refreshing: Task<SavedAuth, Error>?

  var signedIn: Bool { saved?.refresh_token != nil }
  var clientId: String { saved?.client_id ?? "" }

  private static let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Goatify")
  private static let file = dir.appendingPathComponent("auth.json")

  init(saved: SavedAuth?) { self.saved = saved }

  convenience init() {
    self.init(saved: (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode(SavedAuth.self, from: $0) })
  }

  private static func write(_ auth: SavedAuth) throws {
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let data = try JSONEncoder().encode(auth)
    let temp = file.path + ".tmp"
    try? FileManager.default.removeItem(atPath: temp)
    guard FileManager.default.createFile(atPath: temp, contents: data, attributes: [.posixPermissions: 0o600]),
          rename(temp, file.path) == 0 else { throw AuthError(message: "Could not save the sign-in to \(file.path).") }
  }

  private func save(_ auth: SavedAuth) throws {
    try Self.write(auth)
    saved = auth
  }

  func freshAccessToken() async throws -> String? {
    guard let auth = saved, signedIn else { return nil }
    if let token = auth.access_token, let expires = auth.expires_at, expires - Date().timeIntervalSince1970 * 1000 > refreshEarlyMs { return token }
    if let refreshing { return try await refreshing.value.access_token }
    let task = Task { @MainActor in
      let tokens = try await Self.tokenRequest(["grant_type": "refresh_token", "refresh_token": auth.refresh_token ?? "", "client_id": auth.client_id])
      let next = Self.toAuth(auth.client_id, tokens, oldRefresh: auth.refresh_token)
      try self.save(next)
      return next
    }
    refreshing = task
    defer { refreshing = nil }
    do {
      return try await task.value.access_token
    } catch let error as AuthError where [400, 401].contains(error.status) {
      expiredMessage = "Spotify sign-in expired: \(error.message)"
      signOut()
      return nil
    }
  }

  func finishLogin(_ attempt: LoginAttempt, code: String) async throws {
    let tokens = try await Self.tokenRequest([
      "grant_type": "authorization_code", "code": code, "redirect_uri": redirectURI,
      "client_id": attempt.clientId, "code_verifier": attempt.verifier,
    ])
    try save(Self.toAuth(attempt.clientId, tokens, oldRefresh: nil))
    expiredMessage = nil
  }

  func signOut() {
    try? save(SavedAuth(client_id: clientId))
  }

  private static func toAuth(_ clientId: String, _ tokens: Any, oldRefresh: String?) -> SavedAuth {
    SavedAuth(
      client_id: clientId,
      access_token: jsonString(tokens, "access_token"),
      // Spotify only sometimes sends a new refresh token; keep the old one when it does not.
      refresh_token: jsonString(tokens, "refresh_token") ?? oldRefresh,
      expires_at: Date().timeIntervalSince1970 * 1000 + Double(jsonInt(tokens, "expires_in") ?? 3600) * 1000)
  }

  private static func tokenRequest(_ form: [String: String]) async throws -> Any {
    var request = URLRequest(url: tokenURL)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.httpBody = Data(formEncode(form).utf8)
    let (data, response) = try await URLSession.shared.data(for: request)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    let json = try? JSONSerialization.jsonObject(with: data)
    guard (200..<300).contains(status), jsonString(json, "access_token") != nil else {
      throw AuthError(message: jsonString(json, "error_description") ?? jsonString(json, "error") ?? "Spotify answered \(status)", status: status)
    }
    return json as Any
  }
}

private let formAllowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))

func formEncode(_ pairs: [String: String]) -> String {
  pairs.sorted { $0.key < $1.key }
    .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: formAllowed) ?? "")" }
    .joined(separator: "&")
}

enum PKCE {
  static var clientIdPattern: Regex<Substring> { /^[0-9a-fA-F]{32}$/ }
  private static var bareCode: Regex<Substring> { /^[A-Za-z0-9_-]{16,}$/ }

  static func base64url(_ data: Data) -> String {
    data.base64EncodedString().replacingOccurrences(of: "=", with: "")
      .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
  }

  static func randomToken(_ byteCount: Int) -> String {
    var rng = SystemRandomNumberGenerator()
    return base64url(Data((0..<byteCount).map { _ in UInt8.random(in: 0...255, using: &rng) }))
  }

  static func challenge(for verifier: String) -> String {
    base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
  }

  static func newAttempt(clientId: String) -> LoginAttempt {
    let verifier = randomToken(48)
    let state = randomToken(12)
    var url = URLComponents(string: authorizeURL)!
    url.percentEncodedQuery = formEncode([
      "client_id": clientId, "response_type": "code", "redirect_uri": redirectURI, "scope": scopes.joined(separator: " "),
      "state": state, "code_challenge_method": "S256", "code_challenge": challenge(for: verifier),
    ])
    return LoginAttempt(clientId: clientId, verifier: verifier, state: state, url: url.url!)
  }

  enum Redirect: Equatable { case code(String), error(String) }

  static func read(_ text: String, expectedState: String) -> Redirect {
    let pasted = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if pasted.isEmpty { return .error("Paste the address from your browser's address bar first.") }
    if pasted.wholeMatch(of: bareCode) != nil { return .code(pasted) }
    guard let at = pasted.firstIndex(of: "?") else { return .error("That address has no login code in it. Copy the whole address after approving.") }
    var params: [String: String] = [:]
    let query = pasted[pasted.index(after: at)...].split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
    for pair in query.split(separator: "&") {
      guard let eq = pair.firstIndex(of: "="), eq > pair.startIndex else { continue }
      guard let value = String(pair[pair.index(after: eq)...]).replacingOccurrences(of: "+", with: " ").removingPercentEncoding else {
        return .error("That address is garbled. Copy it again from the address bar.")
      }
      params[String(pair[..<eq])] = value
    }
    if let error = params["error"] {
      if error == "access_denied" { return .error("Spotify login was cancelled (error=access_denied). Press esc and sign in again.") }
      let detail = params["error_description"].map { " (\($0))" } ?? ""
      return .error("Spotify returned error=\(error)\(detail). Press esc and sign in again.")
    }
    guard let code = params["code"] else { return .error("That address has no login code in it. Copy the whole address after approving.") }
    guard params["state"] == expectedState else { return .error("That address is from a different login attempt. Start again.") }
    return .code(code)
  }
}
