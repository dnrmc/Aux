<p align="center">
  <img src="web/icons/Icon-512.png" alt="Aux logo" width="120">
</p>

<h1 align="center">Aux</h1>

<p align="center">
  A fast, customizable music player for <a href="https://www.navidrome.org/">Navidrome</a> and other Subsonic-compatible servers.<br>
  One Flutter codebase for Android, Windows, Linux and the web.
</p>

<p align="center">
  <a href="https://github.com/dnrmc/Aux/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/dnrmc/Aux?color=e8582b"></a>
  <a href="LICENSE"><img alt="MIT licence" src="https://img.shields.io/badge/licence-MIT-blue"></a>
  <img alt="Platforms" src="https://img.shields.io/badge/platforms-Android%20%7C%20Windows%20%7C%20Linux%20%7C%20Web-lightgrey">
  <img alt="Built with Flutter" src="https://img.shields.io/badge/built%20with-Flutter-02569B?logo=flutter&logoColor=white">
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="#features">Features</a> ·
  <a href="#build-from-source">Build</a> ·
  <a href="#under-the-hood">Under the hood</a>
</p>

---

Aux talks to your own music server and nothing else: no account, no tracking, no ads. Point it at your server, sign in, and your whole library is there.

- **Handles big libraries.** Playlists of any size load completely and scroll smoothly.
- **Works offline.** Download songs and whole playlists, kept in sync with the server.
- **Yours to arrange.** Choose the bottom bar, build the Home page, set list or grid and sort per page.
- **Native on every platform.** Android home screen widgets, Windows media keys and taskbar buttons, a sidebar layout on wide windows.
- **Updates itself** from the latest release.

## Screenshots

<p align="center">
  <img src="docs/screenshots/phone-home.png" width="23%" alt="Home with mixes, playlists and recently added albums">
  <img src="docs/screenshots/phone-album.png" width="23%" alt="An album with a song playing">
  <img src="docs/screenshots/phone-player.png" width="23%" alt="The player">
  <img src="docs/screenshots/phone-editor.png" width="23%" alt="The smart playlist editor">
</p>

<p align="center">
  <img src="docs/screenshots/desktop-home.png" width="48%" alt="Desktop layout with the sidebar">
  <img src="docs/screenshots/desktop-album.png" width="48%" alt="Desktop layout with the player bar">
</p>

The screenshots use the invented library from `tool/demo_server.py`.

## Features

### Library
- Playlists of any size, every song loaded and scrollable
- Smart playlists: create and edit their rules in the app (Navidrome)
- Artists, albums, search, favorites, scrobbling
- Multi-select: shift-click ranges, ctrl-click, Ctrl+A on desktop, long-press on phones, then add to a playlist, queue, play, download or remove in bulk
- Drag songs onto sidebar playlists on desktop
- Stays in sync: playlists and songs changed elsewhere appear within about 30 seconds, or at once when you return to the app

### Discovery
- Discover and genre mixes on any server; On repeat, Fresh, Forgotten favorites and daily mixes built from your listening history on Navidrome
- Song and artist radio, similar artists
- Internet radio: your server's stations, plus a station finder ([Radio Browser](https://www.radio-browser.info/)) to add more

### Playback
- Gapless playback and optional crossfade
- ReplayGain volume normalisation
- Background playback with notification and lockscreen controls
- Android home screen widgets: now playing, compact player, playlist and station shortcuts
- Windows media keys, media flyout and taskbar buttons

### Offline
- Download songs and whole playlists with a live queue, Wi-Fi only by default and a storage limit (5 GB unless you change it)
- Downloaded playlists and mixes stay in sync with the server
- Optional re-encoding to Opus to save space
- Songs you play are cached on the device (2 GB by default) so replays need no data
- Lower streaming quality on mobile data if you want it

### Make it yours
- Pick the bottom bar buttons: pages, pinned playlists, pinned stations
- Build your Home page, choose list or grid and sort per page
- Accent colour, theme and interface size
- Adapts from a small phone to a wide desktop window

## Install

Grab the latest build from the [releases page](https://github.com/dnrmc/Aux/releases/latest):

| Platform | File | Notes |
|---|---|---|
| Android | `aux-<version>.apk` | Allow installs from this source when asked |
| Windows | `aux-windows-<version>.zip` | Unzip anywhere, run `aux_player.exe` |
| Linux | `aux-linux-<version>.tar.gz` | Extract anywhere, run `./aux_player` |
| Web | Docker | `docker compose up -d --build`, see [Run on the web](#run-on-the-web) |

On Linux you need GTK 3, `libmpv` and `libsecret`. On Debian and Ubuntu: `sudo apt install libgtk-3-0 libmpv2 libsecret-1-0`. Media keys and system media controls are not wired up on Linux yet.

On first launch enter your server address, username and password. Creating, editing and deleting radio stations needs an admin user.

## Run on the web

The web version is a container: nginx serves Aux and passes `/rest`, `/auth`, `/api` and `/discover` through to your server on the same address. There is nothing to set up in the browser and no CORS to configure.

```
git clone https://github.com/dnrmc/Aux.git
cd Aux
NAVIDROME_URL=http://your-server:4533 docker compose up -d --build
```

Then open http://localhost:8080. `NAVIDROME_URL` is where the container reaches your server; the default, `http://host.docker.internal:4533`, is a server on the same machine. Set `AUX_PORT` to change the port, or put both in a `.env` file next to `docker-compose.yml`.

Expose it through your own HTTPS reverse proxy: browsers only offer secure storage on HTTPS or localhost, and an https page cannot call an http server. The web version streams only. Downloads, the play cache and self-update are not available in a browser.

## Server support

Aux works with any server that speaks the Subsonic API. On [Navidrome](https://www.navidrome.org/) you also get smart playlists and the mixes built from your listening history, because those need Navidrome's own API. Navidrome is the only server it has been tested against.

| | Navidrome | Other Subsonic servers |
|---|---|---|
| Browse, search, playback, playlists, favorites, scrobbling | yes | yes |
| Radio, downloads, offline sync | yes | yes |
| Discover and genre mixes | yes | yes |
| Smart playlists | yes | hidden |
| On repeat, Fresh, Forgotten favorites, daily mixes | yes | hidden |

### Songs outside your library

Aux has an optional extra: when your server's address also answers `/discover`, search, radio and mixes include songs you do not have, and you can play, download or save them to the library. That takes a companion service of your own, which is not part of this repository; `lib/api/discover_client.dart` shows the routes it needs. Without one, nothing of this appears and Aux talks to your music server only.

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
flutter build web --release --no-web-resources-cdn
```

No music server to try it with? `python tool/demo_server.py` runs a fake one with an invented library; sign in with any username and password.

Android release builds are signed with your own key. Put an `android/key.properties` with `storeFile`, `password` and `keyAlias` next to the Gradle files; without it the debug key is used. `tool/linux/Dockerfile` is a ready build image for the Linux bundle if you are not on Linux.

## Under the hood

About 10,000 lines of Dart, plus the native pieces below.

- **Two APIs, one client.** The Subsonic API (`/rest`) covers browsing, playback and normal playlists on any compatible server. Navidrome's native API (`/api`) covers smart playlist rules and the play history behind the listening mixes. Aux signs in through the native API first and falls back to plain Subsonic token auth when the server does not offer it, hiding the features that need it.
- **Gapless and crossfade.** Two `just_audio` players run side by side. With crossfade off, the active player holds a two-item playlist for native gapless. With it on, the standby player preloads the next song and the two cross-fade and swap roles. Volume is the user volume times the track's ReplayGain factor, capped by its peak.
- **Offline and caching.** Downloads and the play cache are separate stores. Downloads honour Wi-Fi only and a size limit, retry after stalls, and stay in sync with server playlists. Songs above 1.25 times the chosen Opus bitrate are transcoded on the server, smaller ones are fetched untouched.
- **Local recommendations.** Mixes are built on the device from play counts, dates and genre overlap, with no external service.
- **Native platform code.** Android home screen widgets in Kotlin, fed from Dart over a method channel. Windows media controls in C++/WinRT.
- **Layouts that never overflow.** A vendored package, `packages/scale`, lets the user scale the whole interface. A test sweep (`test/overflow_sweep_test.dart`) renders every screen at the smallest supported window and fails on any overflow.
- **Self-update.** Android installs the new APK, Windows and Linux download the archive and swap the install folder after Aux exits, then restart it. The web build has none, since the host serves the files.
- **Release pipeline.** One script builds the signed APK, the Windows zip and, through Docker, the Linux bundle. The web version is a Dockerfile that builds Flutter from a pinned revision and serves it with nginx.

## Project layout

```
lib/
  api/        Subsonic and Navidrome clients, models, smart playlist rules
  ui/         screens, desktop shell, widgets, brand
  update/     in-app updater
  player.dart       playback, gapless, crossfade, ReplayGain
  downloads.dart    offline downloads
  play_cache.dart   play cache
  mixes.dart        local recommendations
web/          web shell and manifest
docker/       nginx template for the web container
docs/         screenshots
android/      Kotlin widgets and package installer
windows/      C++/WinRT media controls
linux/        GTK runner
packages/scale   interface scaling and overflow test tooling
test/         overflow sweep
```

## Contributing

Issues and pull requests are welcome. Please keep changes small and focused, and run `flutter analyze` and `flutter test` before opening a pull request. `test/overflow_sweep_test.dart` checks every screen on the smallest supported window, so add new screens to it.

## Licence

[MIT](LICENSE). `packages/scale` is a vendored copy of the `scale` package, also MIT.
