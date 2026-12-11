import SwiftUI

struct SeekBar: View {
  var value: Double
  var fill: Color
  var onCommit: (Double) -> Void
  @ViewState private var dragValue: Double?

  var body: some View {
    GeometryReader { geometry in
      let shown = min(1, max(0, dragValue ?? value))
      ZStack(alignment: .leading) {
        Capsule().fill(Theme.track)
        Capsule().fill(fill).frame(width: geometry.size.width * shown)
      }
      .frame(height: 4)
      .frame(maxHeight: .infinity)
      .contentShape(Rectangle())
      .gesture(DragGesture(minimumDistance: 0)
        .onChanged { dragValue = min(1, max(0, $0.location.x / max(1, geometry.size.width))) }
        .onEnded { _ in
          if let dragValue { onCommit(dragValue) }
          dragValue = nil
        })
    }
    .frame(height: 14)
  }
}

struct ProgressRow: View {
  let player: Player
  let track: Track
  var timeFont: CGFloat = 11.5

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { context in
      let position = track.position(at: context.date)
      HStack(spacing: 10) {
        Text(clock(position))
        SeekBar(value: track.durationMs > 0 ? Double(position) / Double(track.durationMs) : 0, fill: Theme.progress) {
          player.seek(toMs: Int($0 * Double(track.durationMs)))
        }
        Text(clock(track.durationMs))
      }
      .font(.system(size: timeFont).monospacedDigit())
      .foregroundStyle(Theme.faint)
    }
  }
}

struct VolumeBar: View {
  let player: Player
  let volume: Int

  var body: some View {
    SeekBar(value: Double(volume) / 100, fill: Theme.secondary) { player.setVolume(Int(($0 * 100).rounded())) }
  }
}

struct IconButton: View {
  let symbol: String
  var color: Color = Theme.bright
  var size: CGFloat = 17
  let label: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: size, weight: .medium))
        .foregroundStyle(color)
        .frame(width: 36, height: 36)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(label)
  }
}

struct PlaybackButtons: View {
  let player: Player
  let track: Track

  var body: some View {
    HStack(spacing: 6) {
      IconButton(symbol: "shuffle", color: track.shuffle ? Theme.green : Theme.muted, size: 15, label: "Shuffle") { player.toggleShuffle() }
      IconButton(symbol: "backward.end.fill", label: "Previous") { player.previous() }
      Button { player.toggle() } label: {
        Image(systemName: track.playing ? "pause.fill" : "play.fill")
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(Color(white: 0.04))
          .frame(width: 44, height: 44)
          .background(Circle().fill(Theme.green))
      }
      .buttonStyle(.plain)
      .accessibilityLabel(track.playing ? "Pause" : "Play")
      IconButton(symbol: "forward.end.fill", label: "Next") { player.next() }
      IconButton(symbol: track.repeatMode == .track ? "repeat.1" : "repeat", color: track.repeatMode == .off ? Theme.muted : Theme.green, size: 15, label: "Repeat") { player.cycleRepeat() }
    }
  }
}

struct KeyHint: View {
  let key: String
  let text: String

  var body: some View {
    HStack(spacing: 4) {
      Text(key).fontWeight(.medium).foregroundStyle(Theme.bright)
      Text(text)
    }
  }
}

func restingText(_ playback: Playback) -> String {
  switch playback {
  case .signedOut: "Sign in to Spotify"
  case .idle: "Nothing playing"
  case .failed: "Spotify unavailable"
  case .loading, .track: "Spotify"
  }
}
