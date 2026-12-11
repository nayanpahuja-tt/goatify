import Foundation

let soloistDown = "Soloist isn't running. Start it with: launchctl kickstart gui/$(id -u)/dev.goatify.soloist"
let soloistMissing = "Soloist isn't installed. Install it with: brew install --cask spotify-soloist"

struct ProcessResult: Sendable {
  var code: Int32
  var out: Data
  var err: Data
}

enum Soloist {
  static let path: String? = ["/opt/homebrew/bin/soloist", "/usr/local/bin/soloist"].first { FileManager.default.isExecutableFile(atPath: $0) }
  static let timeout: TimeInterval = 5

  static func run(_ args: [String]) async -> ProcessResult? {
    guard let path else { return nil }
    return await withCheckedContinuation { continuation in
      DispatchQueue.global().async {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["ctl"] + args
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        do { try process.run() } catch { continuation.resume(returning: nil); return }
        let deadline = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: deadline)
        let outData = out.fileHandleForReading.readDataToEndOfFile()
        let errData = err.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        deadline.cancel()
        continuation.resume(returning: ProcessResult(code: process.terminationStatus, out: outData, err: errData))
      }
    }
  }

  static func ctl(_ args: [String]) async -> String? {
    guard let r = await run(args) else { return soloistMissing }
    if r.code == 0 { return nil }
    let said = (String(decoding: r.err, as: UTF8.self) + "\n" + String(decoding: r.out, as: UTF8.self)).trimmingCharacters(in: .whitespacesAndNewlines)
    if said.range(of: "not running|connect|websocket", options: [.regularExpression, .caseInsensitive]) != nil { return soloistDown }
    return said.split(separator: "\n").first.map(String.init) ?? "soloist ctl exited \(r.code)"
  }

  static func json(_ args: [String]) async -> Any? {
    guard let r = await run(args + ["--json"]), r.code == 0 else { return nil }
    return try? JSONSerialization.jsonObject(with: r.out)
  }

  static func activate() async -> String? { await ctl(["activate"]) }

  // Skipping past a song started on its own ends its one-song context: Spotify jumps back to it paused, and only a further next starts Autoplay.
  static func isPlaying() async -> Bool { jsonString(await now(), "status") == "playing" }

  static func resumeAutoplayIfSkipStopped() async {
    try? await Task.sleep(for: .seconds(2))
    guard let now = await now(), jsonString(now, "status") == "paused" else { return }
    _ = await ctl(["next"])
  }
  static func playAlone(_ uri: String) async -> String? { await ctl(["play", uri]) }

  static func now() async -> Any? {
    let now = await json(["now"])
    return jsonBool(now, "is_active") && jsonString(now, "item", "uri") != nil ? now : nil
  }

  static func queue() async -> [Row]? {
    async let nowRead = json(["now"])
    async let queueRead = json(["queue", "50"])
    let (now, queue) = await (nowRead, queueRead)
    guard jsonBool(now, "is_active"), queue != nil else { return nil }
    let current = trackRow(dig(now, ["item"]), autoplay: false)
    let upcoming = jsonArray(queue, "upcoming").map { trackRow(dig($0, ["item"]), autoplay: jsonString($0, "source") == "autoplay") }
    return ([current] + upcoming).compactMap { $0.map(Row.track) }
  }

  static func cover(_ item: Any?, _ sizes: String...) -> URL? {
    let covers = jsonArray(item, "decorations", "visual_identity", "cover")
    for size in sizes {
      if let url = covers.first(where: { jsonString($0, "size") == size }).flatMap({ jsonString($0, "url") }) { return URL(string: url) }
    }
    return nil
  }

  static func trackRow(_ item: Any?, autoplay: Bool) -> TrackRow? {
    guard let uri = jsonString(item, "uri") else { return nil }
    let creators = jsonArray(item, "decorations", "creators").compactMap { jsonString($0, "entity", "decorations", "identity", "name") }
    return TrackRow(
      uri: uri,
      title: jsonString(item, "decorations", "identity", "name") ?? "",
      artist: creators.joined(separator: ", "),
      album: jsonString(item, "decorations", "parent", "entity", "decorations", "identity", "name") ?? "",
      durationMs: jsonInt(item, "decorations", "playback", "duration_ms") ?? 0,
      art: cover(item, "small", "default"),
      autoplay: autoplay)
  }

  static func playback(_ now: Any, device: String) -> Track {
    let item = dig(now, ["item"])
    let row = trackRow(item, autoplay: false)
    let playing = jsonString(now, "status") == "playing"
    let positionMs = jsonInt(now, "position", "position_ms") ?? 0
    let stampMs = jsonInt(now, "position", "timestamp_ms") ?? 0
    let sinceStampMs = playing && stampMs > 0 ? max(0, Int(Date().timeIntervalSince1970 * 1000) - stampMs) : 0
    return Track(
      uri: row?.uri ?? "",
      playing: playing,
      title: row?.title ?? "",
      artist: row?.artist ?? "",
      album: row?.album ?? "",
      smallArt: cover(item, "small"),
      largeArt: cover(item, "default", "large"),
      progressMs: positionMs + sinceStampMs,
      durationMs: row?.durationMs ?? 0,
      device: device,
      volume: jsonInt(now, "volume"),
      shuffle: jsonBool(now, "options", "shuffle"),
      repeatMode: RepeatMode(api: jsonString(now, "options", "repeat")))
  }
}

@MainActor
final class SoloistTrace {
  var onPlayback: (Any) -> Void = { _ in }
  var onQueueChanged: () -> Void = {}
  var onConnection: (Bool) -> Void = { _ in }
  var onDeviceName: (String) -> Void = { _ in }
  private let restartDelay: Duration = .seconds(5)
  private var process: Process?

  func start() {
    Task { await follow() }
  }

  // `soloist ctl trace` prints "<ms> <json>" per event and ends when Soloist stops, so it is restarted.
  private func follow() async {
    while true {
      if let path = Soloist.path {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["ctl", "trace"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        self.process = process
        if (try? process.run()) != nil {
          do {
            for try await line in pipe.fileHandleForReading.bytes.lines { handle(line) }
          } catch {}
          process.terminate()
        }
      }
      onConnection(false)
      try? await Task.sleep(for: restartDelay)
    }
  }

  func stop() {
    process?.terminate()
  }

  private func handle(_ line: String) {
    if line.hasPrefix("connected to") { onConnection(true); return }
    guard let space = line.firstIndex(of: " "),
          let event = try? JSONSerialization.jsonObject(with: Data(line[line.index(after: space)...].utf8)) else { return }
    onConnection(true)
    switch jsonString(event, "type") {
    case "playback_state": onPlayback(event)
    case "queue_changed": onQueueChanged()
    case "auth_state": if let name = jsonString(event, "device_name") { onDeviceName(name) }
    default: break
    }
  }
}
