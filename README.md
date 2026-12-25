<p align="center"><img src="docs/images/banner.png" alt="Dayan: your music, your mood" width="100%"></p>

<p align="center">
  <a href="https://github.com/dayan0901/dayan-music/actions/workflows/tests.yml"><img src="https://github.com/dayan0901/dayan-music/actions/workflows/tests.yml/badge.svg" alt="Tests"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-GPL--3.0-21db63" alt="Licence: GPL-3.0"></a>
  <img src="https://img.shields.io/badge/Android-7.0%2B-21db63?logo=android&logoColor=white" alt="Android 7.0 or newer">
  <a href="https://dayan0901.github.io/dayan-music/iphone/"><img src="https://img.shields.io/badge/iPhone-in%20Safari-21db63?logo=apple&logoColor=white" alt="iPhone, in Safari"></a>
  <img src="https://img.shields.io/badge/Flutter-3.50-21db63?logo=flutter&logoColor=white" alt="Flutter 3.50">
</p>

<p align="center">
  <b><a href="https://dayan0901.github.io/dayan-music/">Website and download</a></b> ·
  <a href="#features">Features</a> ·
  <a href="docs/ARCHITECTURE.md">How it works</a> ·
  <a href="PRIVACY.md">Privacy</a> ·
  <a href="CONTRIBUTING.md">Contribute</a>
</p>

Dayan is a music app for Android phones and TVs, and for iPhones in the browser, with thirteen complete themes, live lyrics, an
interactive assistant, recommendations from your own taste, and listening
together with a friend. No account, and Dayan adds no ads.

It is based on [Musify](https://github.com/gokadzev/Musify) by Valeri Gokadze
and extends it with its own playback engine, design and features.

## Screenshots

| Home | Player | Friends | Sakura |
|:---:|:---:|:---:|:---:|
| ![Home screen](docs/images/home.webp) | ![Player](docs/images/player.webp) | ![Chat with a friend](docs/images/friends.webp) | ![Sakura theme](docs/images/sakura.webp) |
| **Neon** | **Vinyl** | **Cassette** | **Nimi** |
| ![Neon theme](docs/images/neon.webp) | ![Vinyl theme](docs/images/vinyl.webp) | ![Cassette theme](docs/images/cassette.webp) | ![Nimi theme](docs/images/nimi.webp) |
| **Aurora** | **Dusk** | **Galaxy** | **Pop** |
| ![Aurora theme](docs/images/aurora.webp) | ![Dusk theme](docs/images/dusk.webp) | ![Galaxy theme](docs/images/galaxy.webp) | ![Pop theme](docs/images/pop.webp) |
| **Ocean** | **Rain** | | |
| ![Ocean theme](docs/images/ocean.webp) | ![Rain theme](docs/images/rain.webp) | | |

<sub>Covers in the screenshots are samples.</sub>

## Features

**Listen**
- Search and play, with sound quality that follows your connection
- Offline downloads that continue after the connection drops
- Podcasts and free audiobooks that go on where you stopped
- The last song waits in the bar when you come back
- Swipe to queue, playback speed, smooth fades, skip silence, volume levelling
- Sleep timer that ends softly with the song, wake up with a song of yours
- Home screen widget

**Discover**
- The next songs follow your mood of the moment, and what you skip goes away
- Mood pages and daily mixes worked out on the phone from your own taste
- Follow artists and find their new songs on Home
- Ask Dayan: find a song from half a line, create a mix or playlist, discover
  artists and podcasts, or look back at your listening. It works on the phone,
  without a paid service.
- Like and dislike in the player teach it what you want
- A recap every month, with a small guessing game

**Make it yours**
- Thirteen themes that change shapes, fonts and the whole player, not only colours
- Seventeen palettes, your own colour, or colours from the current cover
- Live lyrics, playlist editor, shareable lyric cards

**Together**
- Invite a friend with a link, chat, send songs, playlists, photos and voice
  messages, and hear the same song at the same moment. Both can choose the
  songs. End-to-end encrypted.

**On the TV**
- The same file runs on Android TV and Google TV: every button works with the
  remote, with a big player and lyrics to read from the sofa

**For everyone**
- A filter for explicit songs, on by default for users under 18

## Install

1. Download the newest APK from
   [the website](https://dayan0901.github.io/dayan-music/#install).
2. Open it on your phone (Android 7.0 or newer).
3. If Android asks, allow installing from this source.

On a TV, open the website in the free app *Downloader* or bring the file on a
USB stick.

**On an iPhone or iPad**, open
[dayan0901.github.io/dayan-music/iphone](https://dayan0901.github.io/dayan-music/iphone/)
in Safari, tap Share, then *Add to Home Screen*. It has the themes, lyrics,
playlists, assistant and friends of the Android app. Songs play in YouTube's own
player there, with its video and sometimes its advertisements, and stop when the
phone is locked. Downloads and the equalizer are only in the Android app.

New versions install over the old one, and your playlists stay.

## Interesting parts of the code

| Problem | Solution |
|---|---|
| Songs took long to start, or never did | [A small engine](lib/services/youtube/song_engine.dart) that needs one light request per song instead of web pages of over a megabyte |
| On slow internet the screen showed one song while another was heard | [Explicit loading states](lib/services/audio_service.dart), guarded by [tests with a slow server](test/desktop/slow_network_native_test.dart) |
| A change at the music source would need an app update | [Online repair](lib/services/youtube/engine_repair.dart): the app finds another way by itself, from built-in spares, a small settings file with a valid Ed25519 signature, or [the client list of yt-dlp](lib/services/youtube/community_ways.dart), and takes only what brings whole songs |
| Friends without accounts or an own server | [Encrypted mailboxes](lib/services/friends/friend_crypto.dart) (X25519, HKDF, AES-GCM) on [several public relays](lib/services/friends/relay_pool.dart) that cannot read them |
| Two phones playing in step | [Clock offsets](lib/services/friends/listen_together.dart), with a message only when something changes |

More in [How it works](docs/ARCHITECTURE.md).

## Build it yourself

You need [Flutter 3.50.4](https://docs.flutter.dev/release/archive) and the
Android SDK (platform 36).

```bash
git clone https://github.com/dayan0901/dayan-music.git
cd dayan-music
flutter pub get
flutter build apk --debug --flavor github
```

Signed release builds, tests and repairs are explained in
[Maintaining Dayan](docs/MAINTAINING.md).

## Please note

- Songs, search and recommendations come from YouTube. Dayan is **not made by,
  or connected to, YouTube or Google**. It hosts no music, and depends on
  services that can change at any time.
- Music belongs to its artists and owners. You are responsible for following
  the terms and laws that apply where you live. Please support the artists you
  love.

## Credits

- [Valeri Gokadze](https://github.com/gokadzev) and all contributors to
  [Musify](https://github.com/gokadzev/Musify), the app Dayan is built on
- [youtube_explode_dart](https://github.com/Hexer10/youtube_explode_dart),
  [yt-dlp](https://github.com/yt-dlp/yt-dlp),
  [just_audio](https://github.com/ryanheise/just_audio),
  [ntfy](https://github.com/binwiederhier/ntfy) and
  [Flutter](https://github.com/flutter/flutter)
- The Dayan version was designed and directed by Dayan, and its code was
  written with the help of an AI assistant (Claude Code)

## Contact

Questions, ideas or business: **dayan09012006@gmail.com**

## Licence

Copyright © 2026 Dayan (changes) and Valeri Gokadze (Musify).

Dayan is free software under the [GNU General Public License v3.0](LICENSE).
You may use, study, share and change it. If you share a changed version, you
must keep these credits, say what you changed, and share its complete source
code under the same licence. It comes with no warranty.
