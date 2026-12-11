import Foundation
import Observation

let seekStepMs = 10_000
let volumeStep = 5

@MainActor @Observable
final class Player {
  private let api: SpotifyAPI
  private(set) var playback: Playback = .loading
  var message: String?
  private(set) var hasPlayed = false
  var soloistConnected = false
  var visible = false {
    didSet { if visible && !oldValue { read() } }
  }
  @ObservationIgnored var onTrackChanged: () -> Void = {}
  @ObservationIgnored var onPlaybackChanged: () -> Void = {}
  @ObservationIgnored private var reading = false
  @ObservationIgnored private var lastRead = Date.distantPast
  @ObservationIgnored private var settleAt = Date.distantPast
  private let settle: TimeInterval = 0.7

  init(api: SpotifyAPI) { self.api = api }

  var track: Track? { playback.track }

  private var pollInterval: TimeInterval {
    switch (track?.playing ?? false, visible) {
    case (true, true): 2.5
    case (true, false), (false, true): 5
    case (false, false): 30
    }
  }

  func start() {
    read()
    Task {
      while true {
        try? await Task.sleep(for: .seconds(1))
        if Date().timeIntervalSince(lastRead) >= pollInterval { read() }
      }
    }
  }

  func read(settled: Bool = false) {
    guard !reading else { return }
    reading = true
    lastRead = Date()
    let startedAt = Date()
    Task {
      let next = await api.readPlayback()
      reading = false
      if !settled && startedAt < settleAt { return }
      if case .failed = next, track != nil { return }
      apply(next)
    }
  }

  func apply(_ next: Playback) {
    let newTrack = next.track.map { $0.uri != track?.uri } ?? false
    if next == playback { return }
    playback = next
    if next.track != nil { hasPlayed = true }
    onPlaybackChanged()
    if newTrack { onTrackChanged() }
  }

  func applySoloist(_ event: Any, deviceName: String) {
    guard jsonBool(event, "is_active"), jsonString(event, "item", "uri") != nil else {
      if track?.device == deviceName { read() }
      return
    }
    guard Date() >= settleAt else { return }
    var next = Soloist.playback(event, device: deviceName)
    if next.volume == nil { next.volume = track?.volume }
    apply(.track(next))
  }

  private func act(_ command: @escaping () async -> String?, change: ((inout Track) -> Void)? = nil) {
    guard var t = track else { return }
    if let change {
      change(&t)
      playback = .track(t)
    }
    message = nil
    settleAt = .distantFuture
    Task {
      message = await command()
      settleAt = Date().addingTimeInterval(settle)
      try? await Task.sleep(for: .seconds(settle))
      read(settled: true)
    }
  }

  func toggle() {
    guard let t = track else { return }
    let api = api
    act(t.playing ? { await api.pause() } : { await api.play() }) { t in
      t.progressMs = t.position()
      t.readAt = Date()
      t.playing.toggle()
    }
  }

  func next() {
    let api = api
    act { await api.next() }
  }

  func previous() {
    let api = api
    act { await api.previous() }
  }

  func toggleShuffle() {
    guard let t = track else { return }
    let on = !t.shuffle
    let api = api
    act({ await api.setShuffle(on) }) { $0.shuffle = on }
  }

  func cycleRepeat() {
    guard let t = track else { return }
    let mode = t.repeatMode.next
    let api = api
    act({ await api.setRepeat(mode) }) { $0.repeatMode = mode }
  }

  func seek(toMs ms: Int) {
    guard let t = track, t.durationMs > 0 else { return }
    let to = max(0, min(t.durationMs, ms))
    let api = api
    act({ await api.seek(to: to) }) { t in
      t.progressMs = to
      t.readAt = Date()
    }
  }

  func seek(by deltaMs: Int) {
    guard let t = track else { return }
    seek(toMs: t.position() + deltaMs)
  }

  func setVolume(_ percent: Int) {
    let to = max(0, min(100, percent))
    let api = api
    act({ await api.setVolume(to) }) { $0.volume = to }
  }

  func volume(by delta: Int) {
    guard let volume = track?.volume else { return }
    setVolume(volume + delta)
  }

  func settleThenRead() {
    settleAt = Date().addingTimeInterval(settle)
    Task {
      try? await Task.sleep(for: .seconds(settle))
      read(settled: true)
    }
  }
}
