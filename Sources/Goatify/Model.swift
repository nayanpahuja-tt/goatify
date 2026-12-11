import Foundation

func dig(_ value: Any?, _ path: [String]) -> Any? {
  path.reduce(value) { ($0 as? [String: Any])?[$1] }
}
func jsonString(_ value: Any?, _ path: String...) -> String? { dig(value, path) as? String }
func jsonInt(_ value: Any?, _ path: String...) -> Int? { (dig(value, path) as? NSNumber)?.intValue }
func jsonBool(_ value: Any?, _ path: String...) -> Bool { (dig(value, path) as? NSNumber)?.boolValue ?? false }
func jsonArray(_ value: Any?, _ path: String...) -> [Any] { dig(value, path) as? [Any] ?? [] }

enum RepeatMode: String, Sendable {
  case off, context, track

  var next: RepeatMode { self == .off ? .context : self == .context ? .track : .off }
  var label: String { self == .off ? "off" : self == .context ? "all" : "track" }

  init(api: String?) { self = RepeatMode(rawValue: api ?? "") ?? .off }
}

struct Track: Sendable, Equatable {
  var uri: String
  var playing: Bool
  var title: String
  var artist: String
  var album: String
  var smallArt: URL?
  var largeArt: URL?
  var progressMs: Int
  var durationMs: Int
  var device: String
  var volume: Int?
  var shuffle: Bool
  var repeatMode: RepeatMode
  var readAt = Date()

  func position(at now: Date = Date()) -> Int {
    min(durationMs, progressMs + (playing ? Int(now.timeIntervalSince(readAt) * 1000) : 0))
  }
}

enum Playback: Sendable, Equatable {
  case loading, signedOut, idle
  case failed(String)
  case track(Track)

  var track: Track? { if case .track(let t) = self { t } else { nil } }
}

struct TrackRow: Sendable, Hashable {
  var uri: String
  var title: String
  var artist: String
  var album: String
  var durationMs: Int
  var art: URL?
  var autoplay = false
}

struct PlaylistRow: Sendable, Hashable {
  var id: String
  var uri: String
  var name: String
  var owner: String
  var count: Int?
  var art: URL?
  var isLiked: Bool { id == likedID }
}

let likedID = "liked"

struct DeviceRow: Sendable, Hashable {
  var id: String
  var name: String
  var type: String
  var active: Bool
  var volume: Int?
}

struct ContextRow: Sendable, Hashable {
  enum Kind: Sendable { case artist, album }
  var kind: Kind
  var uri: String
  var name: String
  var detail: String
  var art: URL?
}

enum Row: Sendable, Hashable {
  case track(TrackRow)
  case playlist(PlaylistRow)
  case device(DeviceRow)
  case context(ContextRow)

  var title: String {
    switch self {
    case .track(let t): t.title
    case .playlist(let p): p.name
    case .device(let d): d.name
    case .context(let c): c.name
    }
  }

  var searchText: String {
    switch self {
    case .track(let t): "\(t.title) \(t.artist) \(t.album)".lowercased()
    default: title.lowercased()
    }
  }
}

enum Page: Sendable {
  case rows([Row], total: Int)
  case failed(String)
}

func clock(_ ms: Int) -> String {
  let s = max(0, ms / 1000)
  return "\(s / 60):" + String(format: "%02d", s % 60)
}

func songs(_ count: Int) -> String { count == 1 ? "1 song" : "\(count) songs" }
