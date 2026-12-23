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
flutter build apk --release --split-per-abi --target-platform=android-arm64 --flavor github
```

Always use `--split-per-abi`: it adds 2000 to the build number, so an APK
without it counts as older and will not install. Never change the application
ID or the key of an app that people already use.

If you publish your own version, use your own application ID, name, logo and
repair key.

## Publishing a version

1. Update `CHANGELOG.md` and `CITATION.cff`, and push the code.
2. Under Releases, make a new release with a new tag (`v10.13.1`) and a short
   title (`Dayan 5.5`), and attach the APK.

The website, `docs/index.html`, finds the newest release by itself: its button
shows the title and downloads the first `.apk` file. It needs no change.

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
