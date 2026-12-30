<img src="docs/icon.png" width="96" alt="NocTune icon">

# NocTune

A music player for Android and iOS, built with Flutter. It plays the music
stored on the device, and can search and play online through extensions. It
needs no account and shows no ads.

## Download

**Latest version: 2.6.0** ([what's new](CHANGELOG.md))

- [NocTune-v2.6.0-arm64-v8a.apk](https://github.com/nischalsir/NocTune/releases/download/v2.6.0/NocTune-v2.6.0-arm64-v8a.apk):
  for almost every phone, and the smaller download.
- [NocTune-v2.6.0-universal.apk](https://github.com/nischalsir/NocTune/releases/download/v2.6.0/NocTune-v2.6.0-universal.apk):
  if the other one does not install.

It installs over an earlier version and keeps your library, playlists and
settings. Older versions are on the [Releases](../../releases) page.

## What it does

- **Home:** Top Picks for You, with your mixes, your albums and playlists
  from online sources; what you played last, on the device or online;
  nine songs to start with one tap, and the newest songs. Edit Home sets
  which sections show and in what order, and albums, artists and playlists can
  be pinned.
- **Mixes:** made fresh every day from your library and what you play
  (favourites, genres, artists, decades, songs you have not heard in a
  while), worked out on the device.
- **Library:** scans the device (Android) or takes imported files, and
  browses by song, album, artist, genre and folder, with sorting, filters
  and a duplicates finder. A song's details, cover and loudness tags can be
  corrected, and a song can be shared, converted or deleted.
- **Albums and mixes:** pages in the colour of their cover, with suggested
  songs, more by the artist and albums of the same genre.
- **Playlists:** your own, with a cover you choose; smart ones that fill
  themselves by rules you set; and ones read from playlist files. Songs you
  do not have go on a wishlist.
- **Player:** the cover on a background in its own colour, a seek bar (plain
  or a wave), the volume, lyrics and a reorderable queue in place, and a
  label for the audio format. Pull the mini-player up to open it; swipe
  sideways to change the track.
- **Playback:** autoplay, a sleep timer, speed and pitch, volume levelling,
  and a volume for each song.
- **Lyrics:** time-synced lyrics that fill word by word, and lyric cards to
  share.
- **Search:** your library and online sources in one place, with pasted links
  and playlists. **Identify Song** names a song playing nearby through the
  microphone.
- **Extensions:** add online sources, set the order they are asked in, see
  whether their services are up, and add repositories of your own.
- **Rewind and statistics:** what you listened to, by month and by year.
- **Audio info:** the format, what is done to the sound, and a spectrum
  analysis that checks whether a lossless file really is one.
- **Equalizer:** Android's equalizer with ready-made shapes, your own saved
  ones, and a preamp.
- **Decoder and output rate (Android):** Android's own decoders or FFmpeg,
  which decodes with headroom so loud files are not clipped, and the sample
  rate handed to Android (the file's own, 48, 96 or 192 kHz).
- **Widget (Android):** a home-screen player with sizes and styles to choose.
  Made larger, it shows the lyrics as they are sung.
- **Two looks:** Glass, and Material in the colours of your wallpaper, where
  it snows from 15 December to 7 January.
- **Languages:** English, Spanish, Portuguese, Russian, Nepali, Hindi and
  Arabic.
- **Updates (Android):** new versions are announced when the app opens, and
  download and install from inside it.
- **Scrobbling:** ListenBrainz and Libre.fm; Last.fm in builds made with an
  API key for it (`--dart-define=LASTFM_API_KEY=…` and `LASTFM_API_SECRET`).
- **Backup:** settings, playlists and history in one file, by hand or
  automatically to a folder you choose.

## Privacy

There is no account and there are no ads, and your music and recordings stay
on the device. The network is used for what you search, play or open online,
for covers, lyrics and extensions, for the online cards on Home and the songs
suggested on album and playlist pages, and to look for updates. Suggestions
send the names of a few songs of that page to an online source. Identify Song
sends a fingerprint of the sound, not the recording, to Shazam, and uses the
microphone only while its page is listening. An account you connect for
scrobbling is told what you play.

## Screenshots

| Home | Player | Lyrics | Library |
|---|---|---|---|
| <img src="docs/screenshots/home.png" width="180" alt="Home with the mixes of the day and what was played last"> | <img src="docs/screenshots/player.png" width="180" alt="The full player, on a background in the colour of the cover"> | <img src="docs/screenshots/lyrics.png" width="180" alt="Time-synced lyrics filling word by word"> | <img src="docs/screenshots/library.png" width="180" alt="The Library, with its lists and what was added last"> |

| Search | Identify Song | Rewind | Settings |
|---|---|---|---|
| <img src="docs/screenshots/search.png" width="180" alt="Search, with quick picks and what is trending"> | <img src="docs/screenshots/identify.png" width="180" alt="Identify Song listening through the microphone"> | <img src="docs/screenshots/rewind.png" width="180" alt="Rewind showing the top artist of each month"> | <img src="docs/screenshots/settings.png" width="180" alt="The Settings page"> |

Shown with sample tracks.

## Running it

```powershell
flutter pub get
flutter run                 # debug, on a connected device
flutter build apk --profile # for measuring real performance
flutter test
flutter test --enable-impeller # the same, on the renderer phones use
flutter analyze
```

The bottom bar's glass selector is only drawn by a renderer with shader
filters, so its tests are skipped by plain `flutter test` and run with
`--enable-impeller`.

The FFmpeg decoder libraries are committed under
`packages/just_audio/android/src/main/jniLibs/`, so ordinary builds do not
need FFmpeg. To rebuild them (in MSYS2 on Windows, or Linux bash):
`tool/build_ffmpeg_decoder.sh <work dir> <NDK path> [CMake bin dir]`.

Android compiles against SDK 37. Kotlin incremental compilation is turned off
in `android/gradle.properties` because the project and the pub cache may sit
on different Windows drives.

## Update checks

The app looks for a newer version among this repository's releases each time
it opens, so a new GitHub release is all it takes to announce an update.
Another HTTPS address can be given when building, and an empty one turns the
checks off, so no request is made:

```powershell
flutter build apk --release --dart-define=NOCTUNE_UPDATE_MANIFEST=
```

With a GitHub address the release tag (`v1.9.2`) is the version, the release
page is where "View Release" goes when there is no APK for the phone, and bulleted lines in the release text are
shown under "What's new".

The address can point at a small JSON file of your own, which
also allows required updates:

```json
{
  "version": "1.2.0",
  "build": 12,
  "url": "https://example.com/noctune/releases/1.2.0",
  "androidUrl": "https://play.google.com/store/apps/details?id=com.nischalpandey.noctune",
  "iosUrl": "https://apps.apple.com/app/id0000000000",
  "notes": ["Synchronised lyrics", "Faster scanning"],
  "minSupported": "1.0.0",
  "mandatory": false
}
```

| Field | Required | Meaning |
|---|---|---|
| `version` | yes | Newest version, as `major.minor.patch`. |
| `build` | no | Build number, compared when versions are equal. |
| `url` | yes | HTTPS page to get the release from. The app only opens it; only GitHub releases install inside the app. |
| `androidUrl`, `iosUrl` | no | Per-platform page, used instead of `url`. On iOS this should be the App Store listing. |
| `notes` | no | Up to five short lines shown under "What's new". |
| `minSupported` | no | Versions older than this must update. |
| `mandatory` | no | `true` makes this update required for everyone. |

How the app uses it:

- It checks after the first screen is up, and falls back to the last good
  copy when offline.
- A file that is malformed, or whose links are not HTTPS, is ignored.
- "Later" silences that version for three days. "Don't remind me" silences it
  for good; a newer version is still announced.
- With a GitHub address the app reads the five newest releases. Once the
  installed version is three or more stable releases behind, the update is
  required.
- A required update shows only the update and cannot be dismissed.
- On Android the APK attached to the GitHub release (`…-arm64-v8a.apk`, or
  `…-universal.apk` for other processors) is downloaded inside the app and
  checked against the SHA-256 GitHub lists for it. Android asks before it is
  installed. The download goes on when the prompt is closed.

The logic lives in `lib/features/startup/update_service.dart`. Bump the app's
own version in `pubspec.yaml` (`version: 1.9.2+17`) for each release.

## Making a release

1. Bump `version:` in `pubspec.yaml` (the build number goes up with every
   build that is handed out) and add the release to `CHANGELOG.md`.
2. Run `flutter test` and `flutter test --enable-impeller`.
3. Build the APKs: once as is for the universal APK, and once with `--split-per-abi` for the smaller
   `arm64-v8a` one. Name them `NocTune-v<version>-universal.apk` and
   `NocTune-v<version>-arm64-v8a.apk`. Release signing reads
   `android/key.properties`, which is not in the repository; it names the
   keystore, its passwords and the key alias. Without it, release builds are
   signed with the debug key.
4. Create a GitHub release tagged `v<version>` and attach both APKs. Lines in
   the release text that start with `- ` are what the app shows under
   "What's new"; use the same lines as `kWhatsNew` in
   `lib/features/startup/whats_new.dart`, which the app shows once after
   updating. Publishing it starts the `iOS build` workflow, which
   attaches an unsigned IPA.

The app icon is drawn by `tool/generate_app_icon.dart`; rerun it with
`flutter test tool/generate_app_icon.dart` after changing the design.

## Project layout

```
lib/
  app/        app shell, navigation, providers
  core/       theme, layout and shared widgets
  data/       database, models, repository
  features/
    home/     shelves, daily mixes and quick play
    library/  browsing, playlists, device scan
    equalizer/ equalizer screen, shapes and preamp
    lyrics/   lyrics view, seek bar, timing offset
    playback/ audio engine, mini-player, full player, queue
    extensions/ online sources, their repositories and downloads
    recognition/ Identify Song
    rewind/   the months and years in music
    search/   library and online search
    settings/ settings, statistics and backup
    startup/  welcome and update popups
  third_party/  bundled open-source code, each with its licence
android/app/src/main/kotlin/…  MediaStore, artwork and device channels
```

## Previewing screens

To look at the main screens without a device, render them to PNG files with
sample data:

```powershell
flutter test tool/preview_screens.dart --dart-define=OUT=C:\some\folder
```

Add `--enable-impeller` to have the bar's glass drawn as a phone draws it,
and `--dart-define=THEME=light` for the light theme.

## Format labels and lyrics

The label under the player's seek bar says what the audio is,
for example `Lossless`, `Hi-Res Lossless` or `AAC 256 kbps`. Tapping it shows
the codec, sample rate, bit depth and what is done to the sound. For a song
from the internet it goes by what the player reads from the stream, not by what
the source claims, and it stays empty when nothing is known.

- It is marked **lossless** only when the file's contents confirm a lossless
  format: the FLAC stream marker, Apple Lossless inside an MP4 container, or
  uncompressed PCM in a WAV header. An extension alone is never enough.
- It says **Dolby Atmos** only when the file is flagged as Atmos (Dolby
  Digital Plus with the JOC extension) *and* the device reports a decoder for
  that format. There is no Atmos switch, and nothing is labelled Atmos on iOS,
  where the app cannot check.
- **Lyrics** come from a file you import for a track, an `.lrc` file beside
  it, or its own tags. When there are none, they are looked up online.
  Time-synced lyrics follow playback; plain lyrics are shown as text.

## Licences

The licences of the open-source software and typefaces bundled with the app
are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and, in the
app, under Settings > About > Open-source licences.

## Developed by Nischal Pandey

Designed and built as a private player for your music.

- Instagram: [@cigsafternischal](https://www.instagram.com/cigsafternischal)
- Email: [nischalpandey.dev@gmail.com](mailto:nischalpandey.dev@gmail.com)
