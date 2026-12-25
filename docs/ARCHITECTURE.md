# How Dayan works

Dayan is a Flutter app. Most of it is Dart; a few Android features (speech,
volume levelling, widget) are written in Kotlin.

```mermaid
flowchart LR
  UI[Screens and themes] --> Player[Player and queue]
  UI --> Taste[Taste, moods, mixes]
  UI --> Friends
  Player --> Engine[Song engine]
  Taste --> Engine
  Engine --> YT[(YouTube)]
  Repair[Online repair] -->|signed settings| Engine
  Friends -->|encrypted| Relay[(ntfy relays)]
  Friends -->|listen together| Player
  Player --> Files[(Downloads)]
```

| Part | Where |
|---|---|
| Song engine, online repair | `lib/services/youtube/` |
| Player and queue | `lib/services/audio_service.dart` |
| Downloads, recommendations | `lib/services/common_services.dart` |
| Taste, moods, mixes | `taste_profile.dart`, `mood_mixes.dart` in `lib/services/` |
| Podcasts and audiobooks | `lib/services/spoken/`, `lib/screens/spoken/` |
| The last session, recap, counter | `last_session.dart`, `monthly_recap.dart`, `usage_counter.dart` in `lib/services/` |
| Friends | `lib/services/friends/` |
| Themes and palettes | `lib/theme/`, `lib/widgets/skins/` |
| Android features | `lib/services/native_bridge.dart`, `android/app/src/main/kotlin/` |

## Starting a song

1. A downloaded file is played directly.
2. Otherwise the engine asks for the song's audio address with one request of
   about 15 KB. A second request starts beside it when the first is slow, as a
   lost packet is a common cause on mobile networks.
3. The audio is requested with a byte range. Without one, the server sends it
   at about playing speed, and the start takes long. Android's player leaves
   the range out at the start of a file, so the app adds it.
4. An address that does not work is replaced once. If that fails too, the new
   song stays on the screen with a message; the old one never comes back.

When the service declines a request, the app accepts that and tells the user.
It does not try to get around it.

## Online repair

The way an app introduces itself to the service changes from time to time. These
few values live in `EngineSettings` and can be replaced by a small
[public file](https://github.com/dayan0901/dayan-online-repair). To keep this
safe:

- the file must carry a valid **Ed25519 signature**; the public key is built in
- a revision number only goes up, so an old file cannot be replayed
- it can change names and versions, but **not** where the app connects
- values are checked for type, length and characters before they are used

## Friends

Two phones, no accounts, and no server of our own.

1. One phone creates a link with a **one-time code** of 100 random bits.
2. The code leads both to the same mailbox, where they exchange X25519 public
   keys. HKDF turns the shared secret into a key for AES-256-GCM and the name
   of a new mailbox.
3. Messages are compressed, encrypted, and passed through
   [ntfy](https://ntfy.sh) relays, which see only a random name and unreadable
   bytes. Receipts make sure that lost messages are sent again.

Free relays limit how much one internet address may send, and on mobile
networks thousands of phones share an address. So phones listen on several
relays and send through two that have room. A phone that wants to join knocks
until it is answered, as the other one may just be asleep.

**Photos and voices** are encrypted with a key of their own, uploaded as a file
and loaded only when the friend asks for it. If the relay has already deleted
the file, the friend's phone is asked to send it again.

**Listening together:** one phone leads. It sends its position only when
something changes. The other works out the difference between the two clocks and
moves to the right place by itself. What the other person chooses is sent as a
wish, which the leading phone fulfils, so there is never a second opinion about
what plays.

**Notifications** need no server either: Android starts a small job about every 15
minutes that reads the mailboxes and opens the messages on the phone. It never
confirms or stores them; that is left to the app.

## Recommendations

Liked songs, playlists, recent plays and listening time give each song and
artist a score. Moods and daily mixes combine these scores with related songs.
All of this happens on the phone.

`current_mood.dart` weighs the last hour: what was heard to the end, skipped or
liked. Songs related to the good ones rise, songs related to skipped ones fall
out, and now and then one from elsewhere is a taster. The next song is worked out
twice in advance, for the case that this one is heard and that it is skipped.

Podcasts and audiobooks have a taste of their own (`SpokenTaste`): how much of a
show was really heard, what was saved or turned down, topics and words of titles.
It never mixes with the taste in music.

## Podcasts and audiobooks

Podcasts are searched like songs and kept only when they are long enough. The
browser version cannot search YouTube and brings a list (`tool/web/make_podcasts.py`). Books
are LibriVox recordings, listed by the Internet Archive; every chapter is an item
in the normal queue, with the id `archive-<book>/<file>`. The player notes the
place in each of them, so a book goes on in the right chapter.

## Counting users

`usage_counter.dart` sends three kinds of notes to GoatCounter: new, today and
now. The phone remembers which ones it has sent, so nobody has to be recognised
on the other side.

## Storage

[Hive](https://pub.dev/packages/hive_ce) boxes: `settings`, `user` (likes,
playlists, history), `userNoBackup` (downloads list, friends and chat keys) and
`cache`.
