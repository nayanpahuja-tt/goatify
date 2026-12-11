import SwiftUI

enum LauncherField: Hashable { case search, actions }

struct LauncherView: View {
  @Bindable var launcher: Launcher
  let signIn: SignIn
  let hotkeyLabel: () -> String
  @FocusState private var focus: LauncherField?

  var body: some View {
    ZStack(alignment: .bottomTrailing) {
      VStack(spacing: 0) {
        if launcher.auth.signedIn {
          header
          if launcher.searching {
            SearchChips(launcher: launcher)
            RowList(launcher: launcher)
          } else if let playlist = launcher.playlistOpen {
            PlaylistHeader(launcher: launcher, playlist: playlist)
            RowList(launcher: launcher)
          } else {
            NowPlayingStrip(launcher: launcher)
            TabsBar(launcher: launcher)
            RowList(launcher: launcher)
          }
          NoticeLine(launcher: launcher)
          ActionBar(launcher: launcher)
        } else {
          SignInView(signIn: signIn)
        }
      }
      if launcher.actionsOpen {
        ActionMenu(launcher: launcher, focus: $focus)
          .padding(.trailing, 12)
          .padding(.bottom, 46)
      }
    }
    .frame(width: 720, height: 504)
    .foregroundStyle(Theme.text)
    .background(Theme.window)
    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
    .onChange(of: launcher.focusRequest, initial: true) { focus = launcher.actionsOpen ? .actions : .search }
  }

  private var header: some View {
    HStack(spacing: 12) {
      if let playlist = launcher.playlistOpen {
        Text(playlist.name)
          .font(.system(size: 12.5))
          .foregroundStyle(Color(white: 0.79))
          .lineLimit(1)
          .padding(.horizontal, 9).padding(.vertical, 3)
          .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.09)))
      } else {
        Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.muted)
      }
      TextField(placeholder, text: $launcher.query)
        .textFieldStyle(.plain)
        .font(.system(size: 17))
        .focused($focus, equals: .search)
      if launcher.searching && launcher.searchList.loading {
        HStack(spacing: 6) {
          ProgressView().controlSize(.mini).tint(Theme.green)
          Text("Searching Spotify")
        }
        .font(.system(size: 12)).foregroundStyle(Theme.muted)
      } else if launcher.playlistOpen != nil {
        Text("⌫ Back").font(.system(size: 11.5)).foregroundStyle(Theme.muted)
      } else {
        Text(hotkeyLabel())
          .font(.system(size: 11.5)).foregroundStyle(Theme.muted)
          .padding(.horizontal, 7).padding(.vertical, 2)
          .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.white.opacity(0.12)))
      }
    }
    .padding(.horizontal, 18)
    .frame(height: 56)
    .hairline(.bottom)
  }

  private var placeholder: String {
    guard let playlist = launcher.playlistOpen else { return "Search songs, artists, playlists" }
    let count = playlist.count ?? launcher.tracksList.total
    return "Filter \(songs(count))"
  }
}

struct NowPlayingStrip: View {
  let launcher: Launcher

  var body: some View {
    let player = launcher.player
    if let track = player.track {
      VStack(spacing: 0) {
        HStack(spacing: 16) {
          ArtView(url: track.largeArt ?? track.smallArt, side: 64, radius: 8)
          VStack(alignment: .leading, spacing: 2) {
            Text(track.title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
            Text(track.album.isEmpty ? track.artist : "\(track.artist) · \(track.album)")
              .font(.system(size: 13)).foregroundStyle(Theme.secondary).lineLimit(1)
            Text(track.device.isEmpty ? " " : "On \(track.device)").font(.system(size: 12)).foregroundStyle(Theme.dim).lineLimit(1)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          PlaybackButtons(player: player, track: track)
        }
        .padding(EdgeInsets(top: 14, leading: 18, bottom: 6, trailing: 18))
        HStack(spacing: 10) {
          ProgressRow(player: player, track: track)
          if let volume = track.volume {
            Image(systemName: "speaker.wave.2.fill").font(.system(size: 11)).foregroundStyle(Theme.faint).padding(.leading, 8)
            VolumeBar(player: player, volume: volume).frame(width: 72)
          }
        }
        .padding(EdgeInsets(top: 0, leading: 18, bottom: 8, trailing: 18))
      }
    } else {
      Text(idleText)
        .font(.system(size: 13)).foregroundStyle(Theme.dim)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
        .padding(.horizontal, 18)
    }
  }

  private var idleText: String {
    if case .idle = launcher.player.playback { return "Nothing playing. Start something from a list below, or press ⌘3 to pick a device." }
    if case .failed(let message) = launcher.player.playback { return message }
    return restingText(launcher.player.playback)
  }
}

struct TabsBar: View {
  let launcher: Launcher

  var body: some View {
    HStack(spacing: 4) {
      ForEach(Launcher.Tab.allCases, id: \.self) { tab in
        let on = launcher.tab == tab
        Button { launcher.show(tab, top: tab == .playlists) } label: {
          HStack(spacing: 8) {
            Text(tab.label).font(.system(size: 13)).foregroundStyle(on ? Theme.text : Color(white: 0.62))
            Text(tab.key).font(.system(size: 11)).foregroundStyle(Theme.dim)
          }
          .padding(.horizontal, 12)
          .frame(height: 30)
          .background(RoundedRectangle(cornerRadius: 7).fill(on ? Color.white.opacity(0.09) : .clear))
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
      Spacer()
      Text(note).font(.system(size: 12)).foregroundStyle(Theme.dim).padding(.trailing, 6)
    }
    .padding(.horizontal, 12)
    .frame(height: 40)
    .hairline(.top)
    .hairline(.bottom)
  }

  private var note: String {
    switch launcher.tab {
    case .queue: "Autoplay continues after your queue"
    case .playlists: "Your library"
    case .devices: "Soloist is this Mac"
    }
  }
}

struct SearchChips: View {
  let launcher: Launcher

  var body: some View {
    HStack(spacing: 6) {
      ForEach(SpotifyAPI.SearchFilter.allCases, id: \.self) { filter in
        let on = launcher.filter == filter
        Button {
          launcher.filter = filter
          launcher.stepFilter(0)
        } label: {
          Text(filter.rawValue)
            .font(.system(size: 12.5))
            .foregroundStyle(on ? Theme.text : Color(white: 0.62))
            .padding(.horizontal, 11).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 7).fill(on ? Color.white.opacity(0.09) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
      Spacer()
      Text("⇥ next filter").font(.system(size: 11.5)).foregroundStyle(Theme.dim)
    }
    .padding(EdgeInsets(top: 10, leading: 14, bottom: 4, trailing: 14))
  }
}

struct PlaylistHeader: View {
  let launcher: Launcher
  let playlist: PlaylistRow

  var body: some View {
    HStack(spacing: 16) {
      PlaylistArt(playlist: playlist, side: 76, radius: 8)
      VStack(alignment: .leading, spacing: 3) {
        Text(playlist.isLiked ? "Collection" : "Playlist").font(.system(size: 11.5)).foregroundStyle(Theme.faint)
        Text(playlist.name).font(.system(size: 20, weight: .bold)).lineLimit(1)
        Text(summary).font(.system(size: 12.5)).foregroundStyle(Theme.muted)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Button { launcher.playPlaylist(shuffle: false) } label: {
        Text("Play").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(white: 0.04))
          .padding(.horizontal, 16).frame(height: 36)
          .background(Capsule().fill(Theme.green))
      }
      .buttonStyle(.plain)
      .fixedSize()
      Button { launcher.playPlaylist(shuffle: true) } label: {
        Text("Shuffle").font(.system(size: 13)).foregroundStyle(Color(white: 0.9))
          .padding(.horizontal, 14).frame(height: 36)
          .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color.white.opacity(0.14)))
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .fixedSize()
    }
    .padding(EdgeInsets(top: 16, leading: 18, bottom: 12, trailing: 18))
  }

  private var summary: String {
    let list = launcher.tracksList
    let count = playlist.count ?? list.total
    var text = songs(count)
    if list.loaded && !list.hasMore && !list.rows.isEmpty {
      let totalMs = list.rows.reduce(0) { sum, row in if case .track(let t) = row { sum + t.durationMs } else { sum } }
      let minutes = totalMs / 60_000
      text += minutes >= 60 ? " · \(minutes / 60) h \(minutes % 60) min" : " · \(minutes) min"
    }
    return text
  }
}

struct PlaylistArt: View {
  let playlist: PlaylistRow
  let side: CGFloat
  let radius: CGFloat

  var body: some View {
    if playlist.isLiked {
      ZStack {
        LinearGradient(colors: [Color(red: 0.36, green: 0.3, blue: 0.88), Theme.green], startPoint: .topLeading, endPoint: .bottomTrailing)
        Image(systemName: "heart.fill").font(.system(size: side * 0.36)).foregroundStyle(.white)
      }
      .frame(width: side, height: side)
      .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    } else {
      ArtView(url: playlist.art, side: side, radius: radius, symbol: "music.note.list")
    }
  }
}

struct NoticeLine: View {
  let launcher: Launcher

  var body: some View {
    let notice = launcher.notice ?? launcher.player.message.map { Notice(text: $0, bad: true) }
    if let notice {
      Text(notice.text)
        .font(.system(size: 11.5))
        .foregroundStyle(notice.bad ? Theme.error : Theme.autoplay)
        .lineLimit(2)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18).padding(.vertical, 6)
    }
  }
}

struct ActionBar: View {
  let launcher: Launcher

  var body: some View {
    HStack(spacing: 16) {
      if launcher.searching {
        Text("A song plays now, then Autoplay picks similar ones")
      } else if launcher.playlistOpen != nil {
        Text("Plays from the selected song, then the rest of the playlist")
      } else {
        HStack(spacing: 6) {
          Circle().fill(launcher.player.soloistConnected ? Theme.green : Theme.error).frame(width: 7, height: 7)
          Text(launcher.player.soloistConnected ? "Soloist" : "Soloist offline")
        }
      }
      Spacer()
      if launcher.selectedRow != nil { KeyHint(key: "↵", text: launcher.selectedVerb) }
      if case .track = launcher.selectedRow { KeyHint(key: "⌘↵", text: "Add to queue") }
      if launcher.searching {
        KeyHint(key: "Esc", text: "Clear")
      } else {
        KeyHint(key: "⌘K", text: "Actions")
          .padding(.horizontal, launcher.actionsOpen ? 6 : 0).padding(.vertical, 2)
          .background(RoundedRectangle(cornerRadius: 5).fill(launcher.actionsOpen ? Color.white.opacity(0.1) : .clear))
      }
    }
    .font(.system(size: 12))
    .foregroundStyle(Theme.muted)
    .lineLimit(1)
    .padding(.horizontal, 16)
    .frame(height: 38)
    .background(Color.black.opacity(0.22))
    .hairline(.top)
  }
}
