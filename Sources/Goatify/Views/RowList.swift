import SwiftUI

struct RowList: View {
  let launcher: Launcher

  var body: some View {
    let list = launcher.list
    let rows = launcher.rows
    Group {
      if let error = list.error {
        note(error)
      } else if rows.isEmpty {
        if list.loading || !list.loaded {
          ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          note(emptyText)
        }
      } else {
        ScrollViewReader { proxy in
          ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
              ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                if let heading = heading(index, rows) {
                  Text(heading)
                    .font(.system(size: 11.5)).foregroundStyle(Theme.faint)
                    .padding(EdgeInsets(top: index == 0 ? 8 : 12, leading: 10, bottom: 4, trailing: 10))
                }
                RowView(launcher: launcher, row: row, index: index, top: isTopResult(index), on: index == launcher.selected)
                  .id(index)
                  .contentShape(Rectangle())
                  .onTapGesture {
                    launcher.selected = index
                    launcher.activate()
                  }
                  .onAppear { if index >= rows.count - 3 { launcher.loadMore() } }
              }
              if list.loading {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(8)
              }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
          }
          .scrollIndicators(.never)
          .onChange(of: launcher.scrollRequest) { proxy.scrollTo(launcher.selected) }
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func note(_ text: String) -> some View {
    Text(text)
      .font(.system(size: 13)).foregroundStyle(Theme.muted)
      .multilineTextAlignment(.center)
      .textSelection(.enabled)
      .padding(24)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var emptyText: String {
    if launcher.searching { return "Nothing on Spotify matches \"\(launcher.trimmedQuery)\"." }
    if launcher.playlistOpen != nil { return launcher.query.isEmpty ? "This playlist has no tracks." : "No loaded track matches \"\(launcher.trimmedQuery)\"." }
    switch launcher.tab {
    case .queue: return "Nothing is queued."
    case .playlists: return "You have no playlists."
    case .devices: return "Spotify can't see any device, not even Soloist. Restart Soloist with: launchctl kickstart -k gui/$(id -u)/dev.goatify.soloist"
    }
  }

  private var searchAll: Bool { launcher.searching && launcher.filter == .all }

  private func isTopResult(_ index: Int) -> Bool { searchAll && index == 0 }

  private func heading(_ index: Int, _ rows: [Row]) -> String? {
    guard launcher.searching else { return nil }
    if searchAll && index == 0 { return "Top result" }
    if index > (searchAll ? 1 : 0) && kind(rows[index]) == kind(rows[index - 1]) { return nil }
    return kind(rows[index])
  }

  private func kind(_ row: Row) -> String {
    switch row {
    case .track: "Songs"
    case .playlist: "Playlists"
    case .device: "Devices"
    case .context(let c): c.kind == .artist ? "Artists" : "Albums"
    }
  }
}

struct RowView: View {
  let launcher: Launcher
  let row: Row
  let index: Int
  let top: Bool
  let on: Bool

  var body: some View {
    HStack(spacing: 12) {
      leading
      VStack(alignment: .leading, spacing: 1) {
        Text(row.title)
          .font(.system(size: top ? 14 : 13.5, weight: top ? .semibold : .medium))
          .foregroundStyle(isPlaying ? Theme.green : Theme.text)
          .lineLimit(1)
        Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if case .track(let t) = row, t.autoplay {
        Text("Autoplay")
          .font(.system(size: 10.5)).foregroundStyle(Theme.autoplay)
          .padding(.horizontal, 7).padding(.vertical, 1)
          .overlay(Capsule().strokeBorder(Theme.green.opacity(0.3)))
      }
      if top {
        Text("↵ \(launcher.selectedVerb)").font(.system(size: 12)).foregroundStyle(Color(white: 0.79))
      } else if !trailing.isEmpty {
        Text(trailing).font(.system(size: 12).monospacedDigit()).foregroundStyle(Theme.faint).frame(minWidth: 36, alignment: .trailing)
      }
    }
    .padding(.horizontal, 10)
    .frame(height: height)
    .background(RoundedRectangle(cornerRadius: 8).fill(on ? Theme.selected : .clear))
  }

  private var height: CGFloat {
    if top { return 56 }
    if launcher.playlistOpen != nil { return 42 }
    return launcher.searching ? 44 : 46
  }

  private var isPlaying: Bool {
    if case .track(let t) = row { return t.uri == launcher.player.track?.uri }
    return false
  }

  @ViewBuilder private var leading: some View {
    let side: CGFloat = top ? 42 : 34
    switch row {
    case .track(let t):
      if launcher.playlistOpen != nil {
        Text(isPlaying ? "▶" : "\(index + 1)")
          .font(.system(size: 12).monospacedDigit())
          .foregroundStyle(isPlaying ? Theme.green : Theme.faint)
          .frame(width: 18, alignment: .trailing)
      } else {
        ArtView(url: t.art, side: side, radius: 5)
      }
    case .playlist(let p):
      PlaylistArt(playlist: p, side: side, radius: 5)
    case .context(let c):
      ArtView(url: c.art, side: side, radius: c.kind == .artist ? side / 2 : 5, symbol: c.kind == .artist ? "person.fill" : "square.stack")
    case .device(let d):
      ZStack {
        RoundedRectangle(cornerRadius: 5).fill(d.active ? Theme.green.opacity(0.25) : Theme.raised)
        Image(systemName: deviceSymbol(d.type)).foregroundStyle(d.active ? Theme.green : Theme.secondary)
      }
      .frame(width: side, height: side)
    }
  }

  private var subtitle: String {
    switch row {
    case .track(let t):
      if launcher.playlistOpen != nil || launcher.searching { return t.artist }
      return t.album.isEmpty ? t.artist : "\(t.artist) · \(t.album)"
    case .playlist(let p):
      let count = p.count.map(songs)
      if p.isLiked { return count ?? "Your liked songs" }
      return ["Playlist", count, p.owner.isEmpty ? nil : "by \(p.owner)"].compactMap { $0 }.joined(separator: " · ")
    case .context(let c):
      return c.detail
    case .device(let d):
      let here = d.name == launcher.deviceName ? "This Mac" : d.type
      return d.active ? "\(here) · playing" : here
    }
  }

  private var trailing: String {
    switch row {
    case .track(let t): clock(t.durationMs)
    case .device(let d): d.active ? d.volume.map { "\($0)%" } ?? "" : ""
    default: ""
    }
  }
}

func deviceSymbol(_ type: String) -> String {
  switch type.lowercased() {
  case "computer": "laptopcomputer"
  case "smartphone": "iphone"
  case "tablet": "ipad"
  case "tv", "castvideo": "tv"
  case "speaker", "castaudio", "avr", "stb", "audiodongle": "hifispeaker"
  case "automobile": "car"
  default: "dot.radiowaves.left.and.right"
  }
}
