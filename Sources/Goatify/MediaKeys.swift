import AppKit
import CoreAudio
import MediaPlayer

@MainActor
final class MediaKeys {
  private let center = MPNowPlayingInfoCenter.default()
  private let preferences: Preferences
  private var playing = false
  private var claimedNowPlaying = false
  private var artworkURL: URL?
  private var otherAudioSince: Date?
  private var otherAudioHandled = true
  // Another app making sound this long while Soloist plays pauses Soloist; shorter sounds are alerts.
  private let otherAudioPauseAfter: TimeInterval = 2.5
  private let otherAudioCheckEvery: TimeInterval = 0.5

  init(preferences: Preferences) {
    self.preferences = preferences
  }

  func start() {
    let commands = MPRemoteCommandCenter.shared()
    commands.playCommand.addTarget { _ in Self.ctl(["play"]) }
    commands.pauseCommand.addTarget { _ in Self.ctl(["pause"]) }
    commands.togglePlayPauseCommand.addTarget { [weak self] _ in
      Task { @MainActor in
        guard let self else { return }
        _ = await Soloist.ctl([self.playing ? "pause" : "play"])
      }
      return .success
    }
    commands.nextTrackCommand.addTarget { _ in
      Task {
        let wasPlaying = await Soloist.isPlaying()
        guard await Soloist.ctl(["next"]) == nil, wasPlaying else { return }
        await Soloist.resumeAutoplayIfSkipStopped()
      }
      return .success
    }
    commands.previousTrackCommand.addTarget { _ in Self.ctl(["prev"]) }
    commands.changePlaybackPositionCommand.addTarget { event in
      guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
      return Self.ctl(["seek", String(Int(event.positionTime * 1000))])
    }
    Timer.scheduledTimer(withTimeInterval: otherAudioCheckEvery, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.watchOtherAudio() }
    }
  }

  nonisolated private static func ctl(_ args: [String]) -> MPRemoteCommandHandlerStatus {
    Task { _ = await Soloist.ctl(args) }
    return .success
  }

  func soloistStopped() {
    playing = false
    center.playbackState = .stopped
  }

  func show(_ state: Any) {
    guard jsonBool(state, "is_active"), let track = Soloist.trackRow(dig(state, ["item"]), autoplay: false) else {
      playing = false
      center.nowPlayingInfo = nil
      center.playbackState = .stopped
      return
    }
    let now = Soloist.playback(state, device: "")
    playing = now.playing
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: track.title,
      MPMediaItemPropertyArtist: track.artist,
      MPMediaItemPropertyAlbumTitle: track.album,
      MPMediaItemPropertyPlaybackDuration: Double(track.durationMs) / 1000,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(jsonInt(state, "position", "position_ms") ?? 0) / 1000,
      MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
    ]
    if let artwork = center.nowPlayingInfo?[MPMediaItemPropertyArtwork] { info[MPMediaItemPropertyArtwork] = artwork }
    center.nowPlayingInfo = info
    // macOS routes media keys only to an app that has reported playing at least once; otherwise the play key launches Music.
    if !claimedNowPlaying {
      claimedNowPlaying = true
      center.playbackState = .playing
    }
    center.playbackState = playing ? .playing : .paused
    let url = now.largeArt
    guard url != artworkURL else { return }
    artworkURL = url
    Task {
      guard let image = await ArtCache.image(url), artworkURL == url, var info = center.nowPlayingInfo else { return }
      info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
      center.nowPlayingInfo = info
    }
  }

  private func watchOtherAudio() {
    guard preferences.pauseForOtherAudio, Self.otherAppPlaying() else {
      otherAudioSince = nil
      otherAudioHandled = false
      return
    }
    let since = otherAudioSince ?? Date()
    otherAudioSince = since
    guard !otherAudioHandled, playing, Date().timeIntervalSince(since) >= otherAudioPauseAfter else { return }
    otherAudioHandled = true
    Task { _ = await Soloist.ctl(["pause"]) }
  }

  private static func audioProperty<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ value: inout T) -> Bool {
    var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var size = UInt32(MemoryLayout<T>.size)
    return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr
  }

  private static func processPath(_ pid: pid_t) -> String {
    var buffer = [CChar](repeating: 0, count: 4096)
    guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return "" }
    return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
  }

  private static func otherAppPlaying() -> Bool {
    var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    let system = AudioObjectID(kAudioObjectSystemObject)
    guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return false }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return false }
    let me = getpid()
    for id in ids {
      var running: UInt32 = 0
      var pid: pid_t = 0
      guard audioProperty(id, kAudioProcessPropertyIsRunningOutput, &running), running != 0,
            audioProperty(id, kAudioProcessPropertyPID, &pid), pid != me else { continue }
      let path = processPath(pid)
      if path.hasSuffix("/soloist") || path.hasPrefix("/usr/") || path.hasPrefix("/System/") { continue }
      return true
    }
    return false
  }
}
