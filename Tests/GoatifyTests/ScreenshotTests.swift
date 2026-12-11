import AppKit
import SwiftUI
import Testing
@testable import Goatify

private let outputDir = ProcessInfo.processInfo.environment["GOATIFY_SCREENSHOTS"]
private let panelColor = Color(red: 28 / 255, green: 29 / 255, blue: 34 / 255)
private let popoverColor = Color(red: 40 / 255, green: 41 / 255, blue: 47 / 255)

@MainActor
@Test(.enabled(if: outputDir != nil))
func renderScreenshots() throws {
  let dir = URL(fileURLWithPath: outputDir!, isDirectory: true)
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  let sample = Sample()

  try save(sample.launcherView, as: "up-next", in: dir, background: panelColor, radius: 14)

  sample.launcher.query = "neon harbor"
  fill(sample.launcher.searchList, sample.searchRows)
  try save(sample.launcherView, as: "search", in: dir, background: panelColor, radius: 14)
  sample.launcher.query = ""

  sample.launcher.tab = .playlists
  sample.launcher.playlist = sample.playlists[1]
  sample.launcher.selected = 2
  fill(sample.launcher.tracksList, sample.playlistTracks)
  try save(sample.launcherView, as: "playlist", in: dir, background: panelColor, radius: 14)
  sample.launcher.playlist = nil

  sample.launcher.tab = .devices
  sample.launcher.selected = 1
  try save(sample.launcherView, as: "devices", in: dir, background: panelColor, radius: 14)

  sample.launcher.tab = .queue
  sample.launcher.selected = 2
  sample.launcher.actionsOpen = true
  sample.launcher.actionSelected = 3
  try save(sample.launcherView, as: "actions", in: dir, background: panelColor, radius: 14)
  sample.launcher.actionsOpen = false

  let mini = MiniPlayerView(player: sample.player, preferences: Preferences(), openLauncher: {}, openSettings: {}, quit: {})
  try save(mini, as: "menu-bar", in: dir, background: popoverColor, radius: 10)

  let signedOut = Auth(saved: nil)
  let signIn = SignIn(auth: signedOut)
  let signInLauncher = Launcher(api: SpotifyAPI(auth: signedOut), player: sample.player, auth: signedOut)
  try save(LauncherView(launcher: signInLauncher, signIn: signIn, hotkeyLabel: { "⌥ M" }), as: "sign-in", in: dir, background: panelColor, radius: 14)
}

@MainActor
private func fill(_ list: PagedList, _ rows: [Row]) {
  list.rows = rows
  list.total = rows.count
  list.loaded = true
}

@MainActor
private func save(_ view: some View, as name: String, in dir: URL, background: Color, radius: CGFloat) throws {
  _ = NSApplication.shared
  let host = NSHostingView(rootView: view.background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(background)))
  let size = host.fittingSize
  host.frame = NSRect(origin: .zero, size: size)
  let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
  window.appearance = NSAppearance(named: .darkAqua)
  window.backgroundColor = .clear
  window.isOpaque = false
  window.contentView = host
  host.layoutSubtreeIfNeeded()
  RunLoop.main.run(until: Date().addingTimeInterval(0.05))
  let rep = try #require(NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
  rep.size = size
  host.cacheDisplay(in: host.bounds, to: rep)
  let png = try #require(rep.representation(using: .png, properties: [:]))
  try png.write(to: dir.appendingPathComponent("\(name).png"))
}

@MainActor
private final class Sample {
  let auth = Auth(saved: SavedAuth(client_id: "00000000000000000000000000000000", access_token: "sample", refresh_token: "sample", expires_at: 4_102_444_800_000))
  let player: Player
  let launcher: Launcher
  let signIn: SignIn
  private var coverCount = 0

  init() {
    let api = SpotifyAPI(auth: auth)
    player = Player(api: api)
    launcher = Launcher(api: api, player: player, auth: auth)
    signIn = SignIn(auth: auth)
    launcher.deviceName = "Mac"
    player.soloistConnected = true
    fill(launcher.queueList, queueRows)
    fill(launcher.playlistsList, playlists.map(Row.playlist))
    fill(launcher.devicesList, devices)
    player.apply(.track(Track(
      uri: "spotify:track:now", playing: true, title: "Night Drive", artist: "Neon Harbor", album: "Coastal Lights",
      smallArt: cover(0.62, 0.38), largeArt: cover(0.62, 0.38), progressMs: 83_000, durationMs: 214_000,
      device: "Mac", volume: 62, shuffle: false, repeatMode: .context)))
  }

  var launcherView: LauncherView { LauncherView(launcher: launcher, signIn: signIn, hotkeyLabel: { "⌥ M" }) }

  private func cover(_ hue: Double, _ hue2: Double) -> URL {
    coverCount += 1
    let id = "sample\(coverCount)"
    ArtCache.images[id] = NSImage(size: NSSize(width: 300, height: 300), flipped: false) { rect in
      NSGradient(colors: [
        NSColor(hue: hue, saturation: 0.65, brightness: 0.85, alpha: 1),
        NSColor(hue: hue2, saturation: 0.75, brightness: 0.35, alpha: 1),
      ])?.draw(in: rect, angle: -45)
      NSColor.white.withAlphaComponent(0.18).setFill()
      NSBezierPath(ovalIn: rect.insetBy(dx: rect.width * 0.28, dy: rect.height * 0.28)).fill()
      return true
    }
    return URL(string: "https://i.scdn.co/image/\(id)")!
  }

  private func track(_ title: String, _ artist: String, _ album: String, _ seconds: Int, _ hue: Double, autoplay: Bool = false, uri: String? = nil) -> Row {
    .track(TrackRow(uri: uri ?? "spotify:track:\(title)", title: title, artist: artist, album: album, durationMs: seconds * 1000, art: cover(hue, hue + 0.15), autoplay: autoplay))
  }

  lazy var queueRows: [Row] = [
    .track(TrackRow(uri: "spotify:track:now", title: "Night Drive", artist: "Neon Harbor", album: "Coastal Lights", durationMs: 214_000, art: cover(0.62, 0.38))),
    track("Paper Satellites", "Mira Vale", "Low Orbit", 197, 0.08),
    track("Glasshouse", "The Quiet Fields", "Glasshouse", 241, 0.33),
    track("Saltwater Static", "Neon Harbor", "Coastal Lights", 188, 0.55),
    track("Amber Hours", "Juno Park", "Slow Weather", 226, 0.12, autoplay: true),
    track("Velvet Underpass", "Kite District", "Underpass", 203, 0.78, autoplay: true),
    track("Lanterns", "Ola Brenn", "Northern Rooms", 259, 0.95, autoplay: true),
    track("Morning Ferry", "Harbour Lights Club", "Crossings", 212, 0.46, autoplay: true),
  ]

  lazy var playlists: [PlaylistRow] = [
    PlaylistRow(id: likedID, uri: "spotify:user:sample:collection", name: "Liked Songs", owner: "", count: 1284),
    PlaylistRow(id: "p1", uri: "spotify:playlist:p1", name: "Late Night Coding", owner: "you", count: 12, art: cover(0.7, 0.5)),
    PlaylistRow(id: "p2", uri: "spotify:playlist:p2", name: "Sunday Slow Start", owner: "you", count: 38, art: cover(0.1, 0.02)),
    PlaylistRow(id: "p3", uri: "spotify:playlist:p3", name: "Run Club 170 BPM", owner: "you", count: 54, art: cover(0.98, 0.85)),
    PlaylistRow(id: "p4", uri: "spotify:playlist:p4", name: "Focus Instrumentals", owner: "Spotify", count: 150, art: cover(0.5, 0.6)),
    PlaylistRow(id: "p5", uri: "spotify:playlist:p5", name: "Road Trip 2026", owner: "you", count: 77, art: cover(0.16, 0.3)),
  ]

  lazy var playlistTracks: [Row] = [
    track("Paper Satellites", "Mira Vale", "Low Orbit", 197, 0.08),
    track("Signal Fire", "Kite District", "Underpass", 233, 0.78),
    .track(TrackRow(uri: "spotify:track:now", title: "Night Drive", artist: "Neon Harbor", album: "Coastal Lights", durationMs: 214_000, art: cover(0.62, 0.38))),
    track("Quiet Compiler", "Ola Brenn", "Northern Rooms", 276, 0.95),
    track("Glasshouse", "The Quiet Fields", "Glasshouse", 241, 0.33),
    track("Midnight Merge", "Juno Park", "Slow Weather", 205, 0.12),
    track("Lowercase", "Mira Vale", "Low Orbit", 182, 0.08),
    track("Tabs Not Spaces", "Harbour Lights Club", "Crossings", 219, 0.46),
    track("Soft Reset", "Kite District", "Underpass", 248, 0.78),
    track("Long Exposure", "The Quiet Fields", "Glasshouse", 301, 0.33),
    track("Last Commit", "Neon Harbor", "Coastal Lights", 237, 0.55),
    track("Dawn Build", "Juno Park", "Slow Weather", 214, 0.12),
  ]

  lazy var devices: [Row] = [
    .device(DeviceRow(id: "d1", name: "Mac", type: "Speaker", active: true, volume: 62)),
    .device(DeviceRow(id: "d2", name: "Pixel 9", type: "Smartphone", active: false)),
    .device(DeviceRow(id: "d3", name: "Living Room TV", type: "TV", active: false)),
    .device(DeviceRow(id: "d4", name: "Kitchen Speaker", type: "Speaker", active: false)),
  ]

  lazy var searchRows: [Row] = [
    .context(ContextRow(kind: .artist, uri: "spotify:artist:nh", name: "Neon Harbor", detail: "Artist", art: cover(0.6, 0.4))),
    .track(TrackRow(uri: "spotify:track:now", title: "Night Drive", artist: "Neon Harbor", album: "Coastal Lights", durationMs: 214_000, art: cover(0.62, 0.38))),
    track("Saltwater Static", "Neon Harbor", "Coastal Lights", 188, 0.55),
    track("Harbor Lights", "Neon Harbor", "Tidal", 231, 0.66),
    track("Last Commit", "Neon Harbor", "Coastal Lights", 237, 0.55),
    .context(ContextRow(kind: .artist, uri: "spotify:artist:hlc", name: "Harbour Lights Club", detail: "Artist", art: cover(0.46, 0.3))),
    .context(ContextRow(kind: .album, uri: "spotify:album:cl", name: "Coastal Lights", detail: "Album · Neon Harbor", art: cover(0.62, 0.38))),
    .context(ContextRow(kind: .album, uri: "spotify:album:t", name: "Tidal", detail: "Album · Neon Harbor", art: cover(0.66, 0.5))),
    .playlist(PlaylistRow(id: "s1", uri: "spotify:playlist:s1", name: "This Is Neon Harbor", owner: "Spotify", count: 42, art: cover(0.6, 0.9))),
  ]
}
