# Maintaining Dayan

## Signed release

Needs Flutter 3.50.4, Java 17 or newer, Android platform 36, build-tools
36.0.0 and NDK 28.2.13676358.

1. Put your key in `android/app/key.jks` and its passwords in
   `android/key.properties` (`storePassword`, `keyPassword`, `keyAlias`).
   Git ignores both. **Never publish them.**
2. Raise the version **and** the number after `+` in `pubspec.yaml`, and set
   the same version in `lib/constants/version.dart`.
3. Build:

```bash
flutter build apk --release --flavor github --target-platform=android-arm,android-arm64,android-x64
```

This makes one APK for all processors. Do not split it: a phone with a 32-bit
Android refuses an app that has only 64-bit code. Build numbers are above 2200
since 5.6. Never change the application ID or the key of an app that people
already use.

If you publish your own version, use your own application ID, name, logo and
repair key.

## Publishing a version

1. Update `CHANGELOG.md` and `CITATION.cff`, and push the code.
2. Under Releases, make a new release with a new tag (`v10.14.0`) and a short
   title (`Dayan 6.0`), and attach the APK.

The website offers the app in `docs/app/`, or the newest release if that has a
higher version. So a new release is enough. To update without a release, replace
the file in `docs/app/` and change both buttons and the size in
`docs/index.html`.

Since 6.5 the app reads `docs/app/latest.json` twice a day and shows a small line
on Home when `build` is higher than its own. It downloads `file` and hands it to
Android only if size and SHA-256 are right. So change this file last, when the
APK can already be downloaded, and write three to six short `notes`.

## Tests

```bash
flutter analyze lib test
flutter test $(ls test/*_test.dart | grep -v live) test/youtube
flutter test test/local_sync
DAYAN_TEST_NTFY=/path/to/ntfy flutter test test/friends
MUSIFY_TEST_LIBMPV=/path/to/libmpv.so dbus-run-session -- flutter test test/desktop test/linux
DAYAN_TEST_YOUTUBE=1 flutter test test/youtube_live_test.dart
```

The last one uses the real service; run it sparingly. In `test/local_sync`, "a
flood of answers is capped…" fails in Musify 10.7.2 as well.

## New songs do not play

1. Run the live test above to see which step fails.
2. Compare the client values with those of
   [yt-dlp](https://github.com/yt-dlp/yt-dlp).
3. Put new values in `builtInEngineSettings` and in `repair/settings.json`, and
   raise `revision` in both.
4. Test with whole songs, then sign: `dart run scripts/make_repair.dart sign`
   (needs `android/repair.key`).
5. Upload `repair/repair.json` to the
   [repair repository](https://github.com/dayan0901/dayan-online-repair).

If the form of the requests or answers changed, `song_engine.dart` and a new
release are needed instead.
