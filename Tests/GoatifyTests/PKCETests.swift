import Testing
@testable import Goatify

// Expected value from Python: base64url(hashlib.sha256(verifier).digest()) without padding.
@Test func challengeIsBase64urlSHA256() {
  #expect(PKCE.challenge(for: "dBjftJeZ4CVP-mJ92K9b4Ss6sJ8z-q3l3sItdWxMaqc") == "CfUWZ_5Z7MZpCgr4OfFRxvme9ZgOvdxqaGW4abGcw2M")
}

@Test func readsPastedRedirects() {
  #expect(PKCE.read("http://127.0.0.1:43821/callback?code=abc123&state=s1", expectedState: "s1") == .code("abc123"))
  #expect(PKCE.read("AQBcodecodecodecode", expectedState: "s1") == .code("AQBcodecodecodecode"))
  #expect(PKCE.read("http://127.0.0.1:43821/callback?code=abc&state=other", expectedState: "s1") == .error("That address is from a different login attempt. Start again."))
  #expect(PKCE.read("http://127.0.0.1:43821/callback?error=access_denied&state=s1", expectedState: "s1") == .error("Spotify login was cancelled (error=access_denied). Press esc and sign in again."))
  #expect(PKCE.read("  ", expectedState: "s1") == .error("Paste the address from your browser's address bar first."))
}
