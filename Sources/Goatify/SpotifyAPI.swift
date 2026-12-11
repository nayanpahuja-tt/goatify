import Foundation

private let apiURL = "https://api.spotify.com/v1"
private let playlistPage = 50
// Spotify allows at most 10 search results per type and request.
private let searchPage = 10
private let searchAllPerType = 5
let rateLimited = "Spotify is limiting requests. Try again in a moment."
let signInFirst = "Sign in to Spotify first."

// JSONSerialization output is never mutated after parsing.
struct APIResult: @unchecked Sendable {
  var status: Int
  var data: Any?
  var errorMessage: String? { jsonString(data, "error", "message") }
}

@MainActor
final class SpotifyAPI {
  let auth: Auth
  var soloistDeviceName = "Soloist"

  init(auth: Auth) { self.auth = auth }

  private func request(_ method: String, _ path: String, body: [String: Any]? = nil) async throws -> APIResult {
    guard let token = try await auth.freshAccessToken() else { return APIResult(status: 0) }
    var request = URLRequest(url: URL(string: apiURL + path)!)
    request.httpMethod = method
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    if method != "GET" {
      if let body {
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
      } else {
        // Spotify rejects commands without a Content-Length, so an empty body is sent.
        request.httpBody = Data()
      }
    }
    let (data, response) = try await URLSession.shared.data(for: request)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    return APIResult(status: status, data: data.isEmpty ? nil : try? JSONSerialization.jsonObject(with: data))
  }

  func get(_ path: String) async throws -> APIResult { try await request("GET", path) }

  private func command(_ method: String, _ path: String, body: [String: Any]? = nil, soloist: [String]? = nil) async -> String? {
    do {
      var r = try await request(method, path, body: body)
      if r.status == 404, await Soloist.activate() == nil { r = try await request(method, path, body: body) }
      // Spotify's servers can lose sight of Soloist while it still holds the session, so it is told directly.
      if r.status == 404, let soloist, await Soloist.ctl(soloist) == nil { return nil }
      if (200..<300).contains(r.status) { return nil }
      if r.status == 0 { return signInFirst }
      if r.status == 404 { return "No active Spotify device. Start Soloist, or pick a device (⌘3)." }
      if r.status == 429 { return rateLimited }
      // 403 covers both a free account and a command Spotify will not allow right now.
      if r.status == 403 { return jsonString(r.data, "error", "reason") == "PREMIUM_REQUIRED" ? "Controls need Spotify Premium." : r.errorMessage ?? "Spotify refused that." }
      return r.errorMessage ?? "Spotify answered \(r.status)"
    } catch {
      return error.localizedDescription
    }
  }

  func play() async -> String? { await command("PUT", "/me/player/play", soloist: ["play"]) }
  func pause() async -> String? { await command("PUT", "/me/player/pause", soloist: ["pause"]) }
  func next() async -> String? { await skipAhead(1) }
  func previous() async -> String? { await command("POST", "/me/player/previous", soloist: ["prev"]) }

  func seek(to ms: Int) async -> String? {
    let at = max(0, ms)
    return await command("PUT", "/me/player/seek?position_ms=\(at)", soloist: ["seek", String(at)])
  }

  func setVolume(_ percent: Int) async -> String? {
    let level = min(100, max(0, percent))
    return await command("PUT", "/me/player/volume?volume_percent=\(level)", soloist: ["volume", String(level)])
  }

  func setShuffle(_ on: Bool) async -> String? {
    await command("PUT", "/me/player/shuffle?state=\(on)", soloist: ["shuffle", on ? "on" : "off"])
  }

  func setRepeat(_ mode: RepeatMode) async -> String? {
    await command("PUT", "/me/player/repeat?state=\(mode.rawValue)", soloist: ["repeat", mode.rawValue])
  }

  func playIn(_ contextUri: String, from trackUri: String? = nil) async -> String? {
    var body: [String: Any] = ["context_uri": contextUri]
    if let trackUri { body["offset"] = ["uri": trackUri] }
    return await command("PUT", "/me/player/play", body: body, soloist: ["play", contextUri])
  }

  func addToQueue(_ uri: String) async -> String? {
    let encoded = uri.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? uri
    return await command("POST", "/me/player/queue?uri=\(encoded)", soloist: ["add-to-queue", uri])
  }

  func playOn(_ deviceId: String) async -> String? {
    await command("PUT", "/me/player", body: ["device_ids": [deviceId], "play": true])
  }

  func skipAhead(_ count: Int) async -> String? {
    let wasPlaying = await Soloist.isPlaying()
    for _ in 0..<count {
      if let failed = await command("POST", "/me/player/next", soloist: ["next"]) { return failed }
    }
    if wasPlaying { Task { await Soloist.resumeAutoplayIfSkipStopped() } }
    return nil
  }


  func readPlayback() async -> Playback {
    do {
      let r = try await get("/me/player?additional_types=episode")
      if r.status == 0 { return .signedOut }
      // The Web API answers 204 while Soloist holds a paused session, so Soloist's own state fills in.
      if r.status == 204 {
        guard let now = await Soloist.now() else { return .idle }
        return .track(Soloist.playback(now, device: soloistDeviceName))
      }
      if r.status == 200 { return Self.playback(r.data) }
      if r.status == 429 { return .failed("Spotify is limiting requests. Trying again soon.") }
      return .failed(r.errorMessage ?? "Spotify answered \(r.status)")
    } catch {
      return .failed(error.localizedDescription)
    }
  }

  static func playback(_ data: Any?) -> Playback {
    guard let item = dig(data, ["item"]) as? [String: Any] else { return .idle }
    let isEpisode = jsonString(item, "type") == "episode"
    let images = isEpisode ? jsonArray(item, "images") : jsonArray(item, "album", "images")
    let volumeSupported = (dig(data, ["device", "supports_volume"]) as? NSNumber)?.boolValue != false
    return .track(Track(
      uri: jsonString(item, "uri") ?? "",
      playing: jsonBool(data, "is_playing"),
      title: jsonString(item, "name") ?? "",
      artist: isEpisode ? jsonString(item, "show", "name") ?? "" : artists(item),
      album: isEpisode ? "" : jsonString(item, "album", "name") ?? "",
      smallArt: image(images.last),
      largeArt: image(images.count > 1 ? images[1] : images.first),
      progressMs: jsonInt(data, "progress_ms") ?? 0,
      durationMs: jsonInt(item, "duration_ms") ?? 0,
      device: jsonString(data, "device", "name") ?? "",
      volume: volumeSupported ? jsonInt(data, "device", "volume_percent") : nil,
      shuffle: jsonBool(data, "shuffle_state"),
      repeatMode: RepeatMode(api: jsonString(data, "repeat_state"))))
  }

  private static func artists(_ item: Any?) -> String {
    jsonArray(item, "artists").compactMap { jsonString($0, "name") }.joined(separator: ", ")
  }

  private static func image(_ entry: Any?) -> URL? {
    jsonString(entry, "url").flatMap(URL.init(string:))
  }

  private static func smallestImage(_ images: [Any]) -> URL? {
    image(images.last)
  }

  static func trackRow(_ item: Any?) -> TrackRow? {
    guard let uri = jsonString(item, "uri") else { return nil }
    let isEpisode = jsonString(item, "type") == "episode"
    return TrackRow(
      uri: uri,
      title: jsonString(item, "name") ?? "",
      artist: isEpisode ? jsonString(item, "show", "name") ?? "" : artists(item),
      album: isEpisode ? "" : jsonString(item, "album", "name") ?? "",
      durationMs: jsonInt(item, "duration_ms") ?? 0,
      art: smallestImage(isEpisode ? jsonArray(item, "images") : jsonArray(item, "album", "images")))
  }

  private static func trackRows(_ items: [Any?]) -> [Row] {
    items.compactMap { trackRow($0).map(Row.track) }
  }

  private func readPage(_ path: String, forbidden: String? = nil, build: (Any?) -> Page) async -> Page {
    do {
      let r = try await get(path)
      if r.status == 200 { return build(r.data) }
      if r.status == 204 { return .rows([], total: 0) }
      if r.status == 0 { return .failed(signInFirst) }
      if r.status == 403, let forbidden { return .failed(forbidden) }
      if r.status == 429 { return .failed(rateLimited) }
      return .failed(r.errorMessage ?? "Spotify answered \(r.status)")
    } catch {
      return .failed(error.localizedDescription)
    }
  }

  func readQueue() async -> Page {
    // The Web API lists a lone song as the whole queue, repeated, so Soloist's own queue wins while it plays.
    if let rows = await Soloist.queue() { return .rows(rows, total: rows.count) }
    return await readPage("/me/player/queue") { data in
      let rows = Self.trackRows([dig(data, ["currently_playing"])] + jsonArray(data, "queue"))
      return .rows(rows, total: rows.count)
    }
  }

  private func readLikedRow() async -> PlaylistRow? {
    async let meRead = try? get("/me")
    async let likedRead = try? get("/me/tracks?limit=1")
    let (me, liked) = await (meRead, likedRead)
    guard let me, me.status == 200, let id = jsonString(me.data, "id"), let liked, liked.status == 200 else { return nil }
    return PlaylistRow(id: likedID, uri: "spotify:user:\(id):collection", name: "Liked Songs", owner: "You", count: jsonInt(liked.data, "total"))
  }

  func readPlaylists(offset: Int) async -> Page {
    if offset > 0 {
      let page = await readPlaylistPage(offset: offset - 1)
      if case .rows(let rows, let total) = page { return .rows(rows, total: total + 1) }
      return page
    }
    async let likedRead = readLikedRow()
    async let pageRead = readPlaylistPage(offset: 0)
    let (liked, page) = await (likedRead, pageRead)
    guard let liked, case .rows(let rows, let total) = page else { return page }
    return .rows([.playlist(liked)] + rows, total: total + 1)
  }

  private func readPlaylistPage(offset: Int) async -> Page {
    await readPage("/me/playlists?limit=\(playlistPage)&offset=\(offset)") { data in
      .rows(jsonArray(data, "items").compactMap(Self.playlistRow), total: jsonInt(data, "total") ?? 0)
    }
  }

  private static func playlistRow(_ p: Any?) -> Row? {
    guard let id = jsonString(p, "id"), let uri = jsonString(p, "uri") else { return nil }
    return .playlist(PlaylistRow(
      id: id, uri: uri, name: jsonString(p, "name") ?? "",
      owner: jsonString(p, "owner", "display_name") ?? jsonString(p, "owner", "id") ?? "",
      // Spotify renamed the track count's field from "tracks" to "items" in 2026.
      count: jsonInt(p, "items", "total") ?? jsonInt(p, "tracks", "total"),
      art: smallestImage(jsonArray(p, "images"))))
  }

  func readPlaylistTracks(_ playlist: PlaylistRow, offset: Int) async -> Page {
    if playlist.isLiked {
      return await readPage("/me/tracks?limit=\(playlistPage)&offset=\(offset)") { data in
        .rows(Self.trackRows(jsonArray(data, "items").map { dig($0, ["track"]) }), total: jsonInt(data, "total") ?? 0)
      }
    }
    let id = playlist.id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? playlist.id
    return await readPage("/playlists/\(id)/items?limit=\(playlistPage)&offset=\(offset)",
                          forbidden: "Spotify does not list this playlist's tracks, because you do not own it. Enter plays it from the start.") { data in
      // Each entry wraps its track in "item" ("track" before 2026).
      .rows(Self.trackRows(jsonArray(data, "items").map { dig($0, ["item"]) ?? dig($0, ["track"]) }), total: jsonInt(data, "total") ?? 0)
    }
  }

  enum SearchFilter: String, CaseIterable, Sendable {
    case all = "All", songs = "Songs", artists = "Artists", albums = "Albums", playlists = "Playlists"

    var apiTypes: String {
      switch self {
      case .all: "track,artist,album,playlist"
      case .songs: "track"
      case .artists: "artist"
      case .albums: "album"
      case .playlists: "playlist"
      }
    }
  }

  func search(_ query: String, filter: SearchFilter, offset: Int) async -> Page {
    let q = query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? query
    let limit = filter == .all ? searchAllPerType : searchPage
    return await readPage("/search?q=\(q)&type=\(filter.apiTypes)&limit=\(limit)&offset=\(offset)") { data in
      let songs = Self.trackRows(jsonArray(data, "tracks", "items"))
      let artists: [Row] = jsonArray(data, "artists", "items").compactMap { a in
        jsonString(a, "uri").map { .context(ContextRow(kind: .artist, uri: $0, name: jsonString(a, "name") ?? "", detail: "Artist", art: Self.smallestImage(jsonArray(a, "images")))) }
      }
      let albums: [Row] = jsonArray(data, "albums", "items").compactMap { a in
        jsonString(a, "uri").map { .context(ContextRow(kind: .album, uri: $0, name: jsonString(a, "name") ?? "", detail: "Album · \(Self.artists(a))", art: Self.smallestImage(jsonArray(a, "images")))) }
      }
      let playlists = jsonArray(data, "playlists", "items").compactMap(Self.playlistRow)
      switch filter {
      case .songs: return .rows(songs, total: jsonInt(data, "tracks", "total") ?? 0)
      case .artists: return .rows(artists, total: jsonInt(data, "artists", "total") ?? 0)
      case .albums: return .rows(albums, total: jsonInt(data, "albums", "total") ?? 0)
      case .playlists: return .rows(playlists, total: jsonInt(data, "playlists", "total") ?? 0)
      case .all:
        let top = Self.topResult(query, songs: songs, artists: artists)
        let rest = (songs + Array(artists.prefix(3)) + Array(albums.prefix(3)) + Array(playlists.prefix(3))).filter { $0 != top }
        let rows = (top.map { [$0] } ?? []) + rest
        return .rows(rows, total: rows.count)
      }
    }
  }

  private static func topResult(_ query: String, songs: [Row], artists: [Row]) -> Row? {
    let q = query.lowercased().trimmingCharacters(in: .whitespaces)
    if let artist = artists.first, artist.title.lowercased().hasPrefix(q) || artist.title.lowercased().contains(q) { return artist }
    return songs.first ?? artists.first
  }

  func readDevices() async -> Page {
    await readPage("/me/player/devices") { data in
      let rows: [Row] = jsonArray(data, "devices").compactMap { d in
        guard let id = jsonString(d, "id"), !jsonBool(d, "is_restricted") else { return nil }
        return .device(DeviceRow(id: id, name: jsonString(d, "name") ?? "", type: jsonString(d, "type") ?? "", active: jsonBool(d, "is_active"), volume: jsonInt(d, "volume_percent")))
      }
      return .rows(rows, total: rows.count)
    }
  }
}
