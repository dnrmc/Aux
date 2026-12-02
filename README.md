<h1 align="center">Aux</h1>

<p align="center">
  A fast, customizable music player for <a href="https://www.navidrome.org/">Navidrome</a> and other Subsonic-compatible servers.<br>
  Android, Windows and Linux. Built with Flutter.
</p>

<p align="center">
  <a href="https://github.com/dnrmc/Aux/releases/latest">Download</a> ·
  <a href="#build-from-source">Build</a> ·
  <a href="LICENSE">MIT licence</a>
</p>

---

Aux talks to your own music server and nothing else: no account, no tracking, no ads. Point it at your server, sign in, and your whole library is there.

It works with any server that speaks the Subsonic API. On [Navidrome](https://www.navidrome.org/) you also get smart playlists and the mixes built from your listening history, which need Navidrome's own API. Navidrome is the only server it has been tested against.

## Features

**Library**
- Playlists of any size, every song loaded and scrollable
- Smart playlists: create and edit their rules in the app (Navidrome)
- Artists, albums, search, favorites, scrobbling
- Multi-select songs: shift-click ranges, ctrl-click, Ctrl+A on desktop, long-press on phones, then add to a playlist, queue, play, download or remove in bulk
- Drag songs onto sidebar playlists on desktop

**Discovery**
- Mixes: Discover and genre mixes on any server; On repeat, Fresh, Forgotten favorites and daily mixes built from your listening on Navidrome
- Song and artist radio, similar artists
- Internet radio: your Navidrome stations, plus a station finder (Radio Browser) to add more

**Playback**
- Gapless playback and optional crossfade
- ReplayGain volume normalisation
- Background playback with notification and lockscreen controls
- Windows media keys, media flyout and taskbar buttons
- Android home screen widgets: now playing, compact player, playlist and station shortcuts

**Offline**
- Download songs and whole playlists, with a live queue, Wi-Fi only by default and a storage limit (5 GB unless you change it)
- Downloaded playlists and mixes stay in sync with the server
- Downloads can be re-encoded to Opus to save space
- Songs you play are cached on the device (2 GB by default) so replays need no data
- Lower streaming quality on mobile data if you want it

**Make it yours**
- Pick the bottom bar buttons: pages, pinned playlists, pinned stations
- Build your Home page, choose list or grid and sort per page
- Accent colour, theme and interface size
- Adapts from a small phone to a wide desktop window, with a sidebar layout at 900 px and up

**Updates**
- Checks this repository's latest release on start and offers to update itself

## Install

Grab the latest build from the [releases page](https://github.com/dnrmc/Aux/releases/latest):

| Platform | File |
|---|---|
| Android | `aux-<version>.apk` |
| Windows | `aux-windows-<version>.zip`, unzip anywhere and run `aux_player.exe` |
| Linux | `aux-linux-<version>.tar.gz`, extract anywhere and run `./aux_player` |

On Linux you need GTK 3, `libmpv` and `libsecret` installed (Debian and Ubuntu: `sudo apt install libgtk-3-0 libmpv2 libsecret-1-0`). Media keys and system media controls are not wired up on Linux yet.

On first launch enter your server address, username and password. Creating, editing and deleting radio stations needs an admin user.

## Build from source

You need [Flutter](https://docs.flutter.dev/get-started/install) with Dart 3.12 or newer. For Android also the Android SDK and a JDK 17 or newer; for Windows, Visual Studio with the C++ desktop workload; for Linux, `clang`, `cmake`, `ninja-build`, `pkg-config`, `libgtk-3-dev`, `libmpv-dev`, `libsecret-1-dev` and `libjsoncpp-dev`.

```
git clone https://github.com/dnrmc/Aux.git
cd Aux
flutter pub get
flutter run
```

Release builds:

```
flutter build apk --release
flutter build windows --release
flutter build linux --release
```

Android release builds are signed with your own key. Put an `android/key.properties` with `storeFile`, `password` and `keyAlias` next to the Gradle files; without it the debug key is used.

## How it works

- The Subsonic API (`/rest`) handles browsing, playback and normal playlists, on any compatible server.
- Navidrome's native API (`/api`) handles smart playlist rules, which Subsonic cannot write, and the play history behind the listening mixes. Aux signs in through it first and falls back to plain Subsonic when the server does not offer it.
- Recommendations are computed on the device from your play counts and dates, with no external service.
- The package `scale` (in `packages/scale`) provides the interface size setting and the overflow tests.

## Contributing

Issues and pull requests are welcome. Please keep changes small and focused, and run `flutter analyze` and `flutter test` before opening a pull request. `test/overflow_sweep_test.dart` checks every screen on the smallest supported window, so add new screens to it.

## Licence

[MIT](LICENSE). `packages/scale` is a vendored copy of the `scale` package, also MIT.
