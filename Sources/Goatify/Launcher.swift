import AppKit
import Carbon.HIToolbox
import Observation

@MainActor @Observable
final class PagedList {
  var rows: [Row] = []
  var total = 0
  var loaded = false
  private(set) var loading = false
  private(set) var error: String?
  @ObservationIgnored private var turn = 0
  @ObservationIgnored private let loadPage: (Int) async -> Page

  init(_ loadPage: @escaping (Int) async -> Page) { self.loadPage = loadPage }

  var hasMore: Bool { !loading && error == nil && rows.count < total }

  func clear() {
    turn += 1
    rows = []
    total = 0
    loaded = false
    loading = false
    error = nil
  }

  func reload() async {
    turn += 1
    let turn = turn
    loading = true
    error = nil
    let page = await loadPage(0)
    guard turn == self.turn else { return }
    loading = false
    loaded = true
    switch page {
    case .failed(let message): error = message; rows = []; total = 0
    case .rows(let next, let count): rows = next; total = count
    }
  }

  func loadMore() async {
    guard hasMore else { return }
    let turn = turn
    loading = true
    let page = await loadPage(rows.count)
    guard turn == self.turn else { return }
    loading = false
    if case .rows(let next, let count) = page, !next.isEmpty {
      rows += next
      total = max(count, rows.count)
    } else {
      total = rows.count
    }
  }
}

struct Notice: Equatable {
  var text: String
  var bad: Bool
}

struct KeyCombo {
  var command: Bool
  var keyCode: Int
  var label: String

  func matches(_ event: NSEvent) -> Bool {
    let flags = event.modifierFlags.intersection([.command, .option, .control])
    return Int(event.keyCode) == keyCode && flags == (command ? [.command] : [])
  }
}

struct Action: Identifiable {
  var id: String
  var group: String
  var title: String
  var key: KeyCombo?
  var run: () -> Void
}

@MainActor @Observable
final class Launcher {
  enum Tab: Int, CaseIterable {
    case queue, playlists, devices

    var label: String { ["Up next", "Playlists", "Devices"][rawValue] }
    var key: String { "⌘\(rawValue + 1)" }
  }

  typealias SearchFilter = SpotifyAPI.SearchFilter

  let api: SpotifyAPI
  let player: Player
  let auth: Auth
  var tab: Tab = .queue
  var query = "" {
    didSet { if query != oldValue { queryChanged() } }
  }
  var filter: SearchFilter = .all
  var playlist: PlaylistRow?
  var selected = 0
  var scrollRequest = 0
  var notice: Notice?
  var actionsOpen = false
  var actionQuery = "" {
    didSet { actionSelected = 0 }
  }
  var actionSelected = 0
  var focusRequest = 0
  var deviceName = "Soloist"
  @ObservationIgnored var hide: (_ returnFocus: Bool) -> Void = { _ in }
  @ObservationIgnored var openSettings: () -> Void = {}
  @ObservationIgnored private var searchTask: Task<Void, Never>?
  private let searchDebounce: Duration = .milliseconds(250)

  let queueList: PagedList
  let playlistsList: PagedList
  let devicesList: PagedList
  let tracksList: PagedList
  let searchList: PagedList

  init(api: SpotifyAPI, player: Player, auth: Auth) {
    self.api = api
    self.player = player
    self.auth = auth
    queueList = PagedList { _ in await api.readQueue() }
    playlistsList = PagedList { await api.readPlaylists(offset: $0) }
    devicesList = PagedList { _ in await api.readDevices() }
    var openPlaylist: () -> PlaylistRow? = { nil }
    var searchQuery: () -> (String, SearchFilter) = { ("", .all) }
    tracksList = PagedList { offset in
      guard let playlist = openPlaylist() else { return .rows([], total: 0) }
      return await api.readPlaylistTracks(playlist, offset: offset)
    }
    searchList = PagedList { offset in
      let (q, f) = searchQuery()
      return await api.search(q, filter: f, offset: offset)
    }
    openPlaylist = { [unowned self] in self.playlist }
    searchQuery = { [unowned self] in (self.trimmedQuery, self.filter) }
  }

  var trimmedQuery: String { query.trimmingCharacters(in: .whitespaces) }
  var searching: Bool { playlistOpen == nil && !trimmedQuery.isEmpty }
  var playlistOpen: PlaylistRow? { tab == .playlists ? playlist : nil }

  var list: PagedList {
    if searching { return searchList }
    if playlistOpen != nil { return tracksList }
    switch tab {
    case .queue: return queueList
    case .playlists: return playlistsList
    case .devices: return devicesList
    }
  }

  var rows: [Row] {
    let rows = list.rows
    guard playlistOpen != nil, !trimmedQuery.isEmpty else { return rows }
    let needle = trimmedQuery.lowercased()
    return rows.filter { $0.searchText.contains(needle) }
  }

  var selectedRow: Row? {
    let rows = rows
    return rows.indices.contains(selected) ? rows[selected] : nil
  }

  func shown() {
    query = ""
    actionsOpen = false
    notice = nil
    focusRequest += 1
    if !playlistsList.loaded { load(playlistsList) }
    if tab != .playlists { load(list) }
  }

  func load(_ list: PagedList) {
    Task {
      await list.reload()
      clampSelection()
    }
  }

  private func clampSelection() {
    selected = max(0, min(selected, rows.count - 1))
  }

  func show(_ tab: Tab, top: Bool = false) {
    self.tab = tab
    query = ""
    actionsOpen = false
    if top { playlist = nil }
    selected = 0
    scrollRequest += 1
    if tab != .playlists || !list.loaded { load(list) }
  }

  func stepTab(_ delta: Int) {
    let count = Tab.allCases.count
    show(Tab(rawValue: (tab.rawValue + delta + count) % count)!)
  }

  func stepFilter(_ delta: Int) {
    let all = SearchFilter.allCases
    filter = all[(all.firstIndex(of: filter)! + delta + all.count) % all.count]
    runSearch(debounced: false)
  }

  private func queryChanged() {
    selected = 0
    scrollRequest += 1
    if playlistOpen != nil { return }
    if trimmedQuery.isEmpty {
      searchTask?.cancel()
      searchList.clear()
      return
    }
    runSearch(debounced: true)
  }

  private func runSearch(debounced: Bool) {
    searchTask?.cancel()
    selected = 0
    searchTask = Task {
      if debounced {
        try? await Task.sleep(for: searchDebounce)
        if Task.isCancelled { return }
      }
      searchList.clear()
      await searchList.reload()
    }
  }

  func move(_ delta: Int) {
    let count = rows.count
    guard count > 0 else { return }
    selected = max(0, min(count - 1, selected + delta))
    scrollRequest += 1
    if selected >= count - 3 { loadMore() }
  }

  func loadMore() {
    let list = list
    guard list.hasMore else { return }
    Task { await list.loadMore() }
  }

  func run(_ command: @escaping () async -> String?, done: String? = nil) {
    notice = nil
    Task {
      let failed = await command()
      notice = failed.map { Notice(text: $0, bad: true) } ?? done.map { Notice(text: $0, bad: false) }
      player.settleThenRead()
      try? await Task.sleep(for: .seconds(0.7))
      if tab != .playlists && !searching { load(list) }
    }
  }

  func activate() {
    let api = api
    let row = selectedRow
    if let playlist = playlistOpen {
      if case .track(let t) = row {
        run { await api.playIn(playlist.uri, from: t.uri) }
      } else if tracksList.loaded {
        run { await api.playIn(playlist.uri) }
      }
      return
    }
    switch row {
    case .playlist(let p):
      if searching {
        run { await api.playIn(p.uri) }
      } else {
        openPlaylist(p)
      }
    case .device(let d):
      run { await api.playOn(d.id) }
    case .context(let c):
      run { await api.playIn(c.uri) }
    case .track where tab == .queue && !searching:
      let first = queueList.rows.first
      let playingNow: Bool = if case .track(let f) = first { f.uri == player.track?.uri } else { false }
      let skips = selected + (playingNow ? 0 : 1)
      if skips > 0 { run { await api.skipAhead(skips) } }
    case .track(let t):
      run { await Soloist.playAlone(t.uri) }
    case nil:
      break
    }
  }

  func openPlaylist(_ p: PlaylistRow) {
    playlist = p
    query = ""
    selected = 0
    scrollRequest += 1
    tracksList.clear()
    load(tracksList)
  }

  func playPlaylist(shuffle: Bool) {
    guard let playlist = playlistOpen else { return }
    let api = api
    run {
      if shuffle, let failed = await api.setShuffle(true) { return failed }
      return await api.playIn(playlist.uri)
    }
  }

  func addSelectedToQueue() {
    guard case .track(let t) = selectedRow else { return }
    let api = api
    run({ await api.addToQueue(t.uri) }, done: "Added to queue: \(t.title)")
  }

  func back() {
    if playlistOpen != nil {
      playlist = nil
      selected = 0
      scrollRequest += 1
    }
  }

  func signOut() {
    auth.signOut()
    player.read()
    queueList.clear()
    playlistsList.clear()
    devicesList.clear()
    tracksList.clear()
    playlist = nil
    actionsOpen = false
  }

  var selectedVerb: String {
    if playlistOpen != nil { return "Play from here" }
    switch selectedRow {
    case .playlist where !searching: return "Open"
    case .device: return "Play here"
    case .track where tab == .queue && !searching: return "Skip to"
    default: return "Play"
    }
  }

  var actions: [Action] {
    let p = player
    let t = player.track
    var list: [Action] = []
    if let row = selectedRow {
      list.append(Action(id: "play-selected", group: row.title, title: selectedVerb, key: KeyCombo(command: false, keyCode: kVK_Return, label: "↵")) { [unowned self] in activate() })
      if case .track = row {
        list.append(Action(id: "queue-selected", group: row.title, title: "Add to queue", key: KeyCombo(command: true, keyCode: kVK_Return, label: "⌘↵")) { [unowned self] in addSelectedToQueue() })
      }
    }
    let playback = "Playback"
    list += [
      Action(id: "toggle", group: playback, title: t?.playing == true ? "Pause" : "Play", key: KeyCombo(command: true, keyCode: kVK_ANSI_P, label: "space · ⌘P")) { p.toggle() },
      Action(id: "next", group: playback, title: "Next track", key: KeyCombo(command: true, keyCode: kVK_RightArrow, label: "⌘→")) { p.next() },
      Action(id: "previous", group: playback, title: "Previous track", key: KeyCombo(command: true, keyCode: kVK_LeftArrow, label: "⌘←")) { p.previous() },
      Action(id: "seek-ahead", group: playback, title: "Seek ahead 10 s", key: KeyCombo(command: true, keyCode: kVK_ANSI_RightBracket, label: "⌘]")) { p.seek(by: seekStepMs) },
      Action(id: "seek-back", group: playback, title: "Seek back 10 s", key: KeyCombo(command: true, keyCode: kVK_ANSI_LeftBracket, label: "⌘[")) { p.seek(by: -seekStepMs) },
      Action(id: "volume-up", group: playback, title: "Volume up", key: KeyCombo(command: true, keyCode: kVK_UpArrow, label: "⌘↑")) { p.volume(by: volumeStep) },
      Action(id: "volume-down", group: playback, title: "Volume down", key: KeyCombo(command: true, keyCode: kVK_DownArrow, label: "⌘↓")) { p.volume(by: -volumeStep) },
      Action(id: "shuffle", group: playback, title: "Shuffle: \(t?.shuffle == true ? "on" : "off")", key: KeyCombo(command: true, keyCode: kVK_ANSI_S, label: "⌘S")) { p.toggleShuffle() },
      Action(id: "repeat", group: playback, title: "Repeat: \(t?.repeatMode.label ?? "off")", key: KeyCombo(command: true, keyCode: kVK_ANSI_R, label: "⌘R")) { p.cycleRepeat() },
    ]
    let goTo = "Go to"
    list += [
      Action(id: "tab-queue", group: goTo, title: "Up next", key: KeyCombo(command: true, keyCode: kVK_ANSI_1, label: "⌘1")) { [unowned self] in show(.queue) },
      Action(id: "tab-playlists", group: goTo, title: "Playlists", key: KeyCombo(command: true, keyCode: kVK_ANSI_2, label: "⌘2")) { [unowned self] in show(.playlists, top: true) },
      Action(id: "tab-devices", group: goTo, title: "Devices", key: KeyCombo(command: true, keyCode: kVK_ANSI_3, label: "⌘3")) { [unowned self] in show(.devices) },
    ]
    let spotify = "Spotify"
    list += [
      Action(id: "settings", group: spotify, title: "Settings…", key: KeyCombo(command: true, keyCode: kVK_ANSI_Comma, label: "⌘,")) { [unowned self] in openSettings() },
      Action(id: "sign-out", group: spotify, title: "Sign out", key: nil) { [unowned self] in signOut() },
    ]
    return list
  }

  var filteredActions: [Action] {
    let needle = actionQuery.trimmingCharacters(in: .whitespaces).lowercased()
    guard !needle.isEmpty else { return actions }
    return actions.filter { "\($0.group) \($0.title)".lowercased().contains(needle) }
  }

  func toggleActions() {
    actionsOpen.toggle()
    actionQuery = ""
    actionSelected = 0
    focusRequest += 1
  }

  func runAction(_ action: Action) {
    actionsOpen = false
    focusRequest += 1
    action.run()
  }

  func handle(_ event: NSEvent) -> Bool {
    guard auth.signedIn else { return false }
    let flags = event.modifierFlags.intersection([.command, .option, .control])
    let code = Int(event.keyCode)
    if flags == [.command] && code == kVK_ANSI_K { toggleActions(); return true }
    if let action = actions.first(where: { $0.key?.command == true && $0.key?.matches(event) == true }) {
      runAction(action)
      return true
    }
    if actionsOpen { return handleActionMenu(code, flags: flags) }
    guard flags.isEmpty else { return false }
    switch code {
    case kVK_Escape:
      if !query.isEmpty { query = "" } else { hide(true) }
    case kVK_Return, kVK_ANSI_KeypadEnter: activate()
    case kVK_UpArrow: move(-1)
    case kVK_DownArrow: move(1)
    case kVK_Tab:
      let delta = event.modifierFlags.contains(.shift) ? -1 : 1
      if searching { stepFilter(delta) } else if playlistOpen == nil { stepTab(delta) }
    case kVK_Delete where query.isEmpty: back()
    case kVK_Space where query.isEmpty: player.toggle()
    default: return false
    }
    return true
  }

  private func handleActionMenu(_ code: Int, flags: NSEvent.ModifierFlags) -> Bool {
    guard flags.isEmpty else { return false }
    let shown = filteredActions
    switch code {
    case kVK_Escape:
      actionsOpen = false
      focusRequest += 1
    case kVK_Delete where actionQuery.isEmpty:
      actionsOpen = false
      focusRequest += 1
    case kVK_UpArrow: actionSelected = max(0, actionSelected - 1)
    case kVK_DownArrow: actionSelected = min(max(0, shown.count - 1), actionSelected + 1)
    case kVK_Return, kVK_ANSI_KeypadEnter:
      if shown.indices.contains(actionSelected) { runAction(shown[actionSelected]) }
    default: return false
    }
    return true
  }
}
