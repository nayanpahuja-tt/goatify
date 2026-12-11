import SwiftUI

struct MiniPlayerView: View {
  let player: Player
  let preferences: Preferences
  let openLauncher: () -> Void
  let openSettings: () -> Void
  let quit: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if let track = player.track {
        ArtView(url: track.largeArt ?? track.smallArt, size: CGSize(width: 272, height: 200), radius: 8) { ArtPlaceholder() }
        VStack(alignment: .leading, spacing: 2) {
          Text(track.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
          Text(track.artist).font(.system(size: 12.5)).foregroundStyle(Theme.secondary).lineLimit(1)
          if !track.device.isEmpty {
            Text("On \(track.device)").font(.system(size: 11)).foregroundStyle(Theme.dim).lineLimit(1)
          }
        }
        ProgressRow(player: player, track: track, timeFont: 11)
        HStack {
          PlaybackButtons(player: player, track: track)
        }
        .frame(maxWidth: .infinity)
        if let volume = track.volume {
          HStack(spacing: 8) {
            Image(systemName: "speaker.wave.2.fill").font(.system(size: 11))
            VolumeBar(player: player, volume: volume)
            Text("\(volume)%").font(.system(size: 11).monospacedDigit()).frame(width: 32, alignment: .trailing)
          }
          .foregroundStyle(Theme.faint)
        }
      } else {
        Text(restingText(player.playback)).font(.system(size: 13)).foregroundStyle(Theme.muted)
      }
      if let message = player.message {
        Text(message).font(.system(size: 11)).foregroundStyle(Theme.error).fixedSize(horizontal: false, vertical: true)
      }
      Color.white.opacity(0.08).frame(height: 1)
      menuRow("Open launcher", key: preferences.hotkeyLabel, action: openLauncher)
      menuRow("Settings…", key: "⌘ ,", action: openSettings)
      menuRow("Quit Goatify", key: "⌘ Q", action: quit)
    }
    .padding(14)
    .frame(width: 300)
    .foregroundStyle(Theme.text)
  }

  private func menuRow(_ title: String, key: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack {
        Text(title).foregroundStyle(Color(white: 0.85))
        Spacer()
        Text(key).foregroundStyle(Theme.faint)
      }
      .font(.system(size: 12.5))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}
