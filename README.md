# Goatify

Goatify is a keyboard-first Spotify controller for the Mac, in the style of Raycast. Press ⌥M from
any app, type to search Spotify, press ↵ to play. Music plays through
[Spotify Soloist](https://developer.spotify.com/documentation/soloist), a headless Spotify Connect
speaker that runs in the background, so you do not need the Spotify desktop app. Goatify also puts
a mini player in the menu bar and answers the keyboard's media keys and Control Centre.

![Up next](docs/screenshots/up-next.png)

| Search | Playlist |
| --- | --- |
| ![Search](docs/screenshots/search.png) | ![Playlist](docs/screenshots/playlist.png) |
| **Devices** | **⌘K actions** |
| ![Devices](docs/screenshots/devices.png) | ![Actions](docs/screenshots/actions.png) |
| **Menu bar** | **Sign-in** |
| ![Menu bar](docs/screenshots/menu-bar.png) | ![Sign-in](docs/screenshots/sign-in.png) |

## Requirements

- Apple Silicon Mac (Soloist ships for arm64 only), macOS 14 or later.
- Spotify Premium.
- Xcode Command Line Tools (Swift 6). Full Xcode is not needed.
- [Homebrew](https://brew.sh) to install Soloist.

## Setup

1. **Install the Command Line Tools.**

   ```sh
   xcode-select --install
   ```

2. **Install Soloist and give it an API key.**

   ```sh
   brew install --cask spotify-soloist
   ```

   Open https://developer.spotify.com/dashboard/soloist, log in with your Premium account and
   generate a Soloist API key. Then run the command below and paste the key (it is read from the
   terminal and not shown):

   ```sh
   soloist setup-api-key
   ```

3. **Create a Spotify developer app** for the Web API (search, playlists, devices):

   - Open https://developer.spotify.com/dashboard and click **Create app**. Name and description
     can be anything.
   - Set the redirect URI to exactly `http://127.0.0.1:43821/callback`.
   - Tick **Web API** and save.
   - Copy the app's **Client ID**. You need it in step 6.

   Nothing listens on port 43821. Sign-in uses PKCE: Goatify opens Spotify's login page in your
   browser, Spotify redirects to that address, the page fails to load, and you paste the address
   back into Goatify. Goatify asks for these scopes: `user-read-playback-state`,
   `user-modify-playback-state`, `user-read-currently-playing`, `playlist-read-private`,
   `playlist-read-collaborative`, `user-library-read`.

4. **Clone and install.**

   ```sh
   git clone https://github.com/nayanpahuja-tt/goatify.git
   cd goatify
   scripts/install.sh
   ```

   This builds `build/Goatify.app`, copies it to `~/Applications`, and adds two launchd agents
   that start at login:

   - `dev.goatify.soloist` runs `soloist -n Mac -w 127.0.0.1:0` (Spotify sees a speaker called
     "Mac"). It restarts if it crashes. Log: `~/Library/Logs/soloist.log`.
   - `dev.goatify.app` runs Goatify. It restarts if it crashes; choosing Quit keeps it closed until
     the next login.

   If you already run Soloist yourself, skip its agent with `scripts/install.sh --no-soloist`
   (or `GOATIFY_NO_SOLOIST=1`). Goatify finds Soloist at `/opt/homebrew/bin/soloist` or
   `/usr/local/bin/soloist`. Rerunning the script is safe; it replaces the app and reloads the agents.

5. **Pair Soloist with your account, once.** Open Spotify on your phone or another computer on the
   same network, open the device picker and choose **Mac**. Soloist stores the session in
   `~/Library/Application Support/soloist` and restores it on every later start. You do not need
   `soloist --pair`; that is only for replacing a stored session (for example, switching accounts).

6. **Sign in to Goatify.** Press ⌥M. Paste the Client ID from step 3 and click
   **Open Spotify sign-in**. Approve in the browser, copy the address the browser lands on (it
   starts with `http://127.0.0.1:43821/callback?code=`) and paste it into Goatify.

## Keys

| Key | Does |
| --- | --- |
| ⌥M (changeable in Settings) | Show or hide the launcher from any app |
| type | Search Spotify (or filter an open playlist) |
| ↑ ↓ | Move the selection |
| ↵ | Play the selection; open a playlist; skip to a queued song; move playback to a device |
| ⌘↵ | Add the selected song to the queue |
| ⇥ / ⇧⇥ | Next search filter (All, Songs, Artists, Albums, Playlists); without a search, next tab |
| ⌘1 ⌘2 ⌘3 | Up next, Playlists, Devices |
| space (empty field), ⌘P | Play or pause |
| ⌘→ ⌘← | Next, previous track |
| ⌘] ⌘[ | Seek 10 s ahead, back |
| ⌘↑ ⌘↓ | Volume up, down 5% |
| ⌘S ⌘R | Shuffle, repeat (off, all, track) |
| ⌘K | All actions, with a filter field |
| ⌘, | Settings |
| ⌫ (empty field) | Back out of a playlist |
| Esc | Clear the search, else hide |

## What it does

- **Up next**: the current track and Soloist's queue, with Autoplay picks marked. ↵ skips ahead to a row.
- **Playlists**: Liked Songs first, then your playlists, loaded 50 at a time. Opening one shows its
  tracks with Play and Shuffle; typing filters the tracks.
- **Search**: songs, artists, albums and playlists, with a top result. A song plays alone and
  Autoplay continues with similar songs.
- **Devices**: every Spotify Connect device on your account; ↵ moves playback there.
- **Now playing**: art, controls, seekable progress and volume at the top of the launcher.
- Commands go through the Web API. If Spotify has lost sight of Soloist, Goatify wakes Soloist
  and retries, then falls back to `soloist ctl`.

## Menu bar

A note icon with the playing title. Click it for a mini player: cover, progress, controls,
volume, and Open launcher, Settings, Quit. The title can be turned off in Settings.

## Media keys and Control Centre

Play/pause, next and previous keys, and the Control Centre Now Playing widget, control Soloist
directly. macOS gives media keys to the app that last reported playback, so Goatify must be running.

## Settings

⌘, in the launcher or Settings… in the menu bar:

- Shortcut that opens the launcher.
- Show the playing title next to the menu bar icon.
- Pause Soloist while another app plays sound (on by default).
- Sign out (keeps the Client ID).

## Troubleshooting

- **"Soloist offline" in the launcher, or no device listed.** Restart Soloist:
  `launchctl kickstart -k gui/$(id -u)/dev.goatify.soloist`, then check
  `~/Library/Logs/soloist.log`.
- **Soloist stopped working after a few months.** Soloist builds expire after 90 days. Update:
  `brew upgrade --cask spotify-soloist`, then restart it as above.
- **Devices tab is empty or "Mac" is missing.** Soloist is not running or not paired. Restart it,
  then pick **Mac** once in the Spotify app on your phone (setup step 5).
- **The play key opens Apple Music.** Goatify is not running. Start it with
  `launchctl kickstart gui/$(id -u)/dev.goatify.app`, or open `~/Applications/Goatify.app`.
- **"Spotify sign-in expired".** Press ⌥M and sign in again; the Client ID is remembered.
- **"Controls need Spotify Premium".** Playback control requires Premium.

## Files

- Sign-in: `~/Library/Application Support/Goatify/auth.json` (mode 0600).
- Album art cache: `~/Library/Caches/dev.goatify.app/art`.
- Settings: the `dev.goatify.app` defaults domain.
- Launchd agents: `~/Library/LaunchAgents/dev.goatify.app.plist`, `~/Library/LaunchAgents/dev.goatify.soloist.plist`.

## Uninstall

```sh
scripts/uninstall.sh           # removes the app and both launchd agents, keeps sign-in and settings
scripts/uninstall.sh --purge   # also deletes sign-in, settings and the art cache
```

Soloist itself stays installed: `brew uninstall --cask spotify-soloist` removes it.

## Building and tests

```sh
scripts/build.sh   # builds build/Goatify.app (ad-hoc signed)
```

The Command Line Tools ship the swift-testing macro plugin outside the default search path, so
tests need a plugin path:

```sh
swift test -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
```

The screenshots are rendered offscreen from the app's own SwiftUI views with made-up sample data
(no account, no network, no screen capture). To regenerate them:

```sh
GOATIFY_SCREENSHOTS=docs/screenshots swift test --filter renderScreenshots \
  -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
```

The build prints two linker warnings about missing `CommandLineTools/Developer` search paths;
they are harmless.
