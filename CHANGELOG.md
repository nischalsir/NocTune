# Changelog

Versions follow [Semantic Versioning](https://semver.org). The number after
`+` in `pubspec.yaml` is the Android build number and goes up with every
build that is distributed.

Release channels:

- **Pre-release**: passes the automated checks, not yet confirmed on a device.
- **Stable**: also confirmed on a real device.

## 2.6.0 (build 38) - 2026-12-31

Passes the automated checks and was tried on an emulator; not run on a phone
before publishing. Both APKs carry version code `2038`.

### Added

- Holiday snow in the Material look: a light snowfall behind the pages from
  15 December to 7 January, which settles on the mini-player and the bar.
  Settings, Layout turns it off
- Lyrics in the player widget. Make it three rows high or more, and the line
  being sung stands in it with the ones after it. The widget's settings turn
  them off

### Changed

- Romanized lyrics are off until you turn them on in the lyrics settings. A
  choice you made before stays

### Fixed

- The widgets drew their picture too small and ran over their edges on
  phones with very sharp screens.
- Songs saved by other apps could not be moved to new folders. NocTune now
  asks Android once for all of them, and says why when it can't move some.
  Their lyrics files come along as copies.
- When the phone blocks a new widget without a word, NocTune names the
  permission it needs and opens its page.
- Recommended for You offered songs for download that are already on the phone.
- A song whose new name only changed its capitals could be lost if the phone
  refused to rename it.

## 2.5.0 (build 37) - 2026-12-30

Passes the automated checks and was installed on a phone before publishing.
Both APKs carry version code `2037`.

### Added

- A second look: Material, in the colours of your wallpaper, with its own
  pages, player, Home and opening animation. Choose Glass or Material in
  Settings, Appearance
- Updates download and install inside the app, with progress in a notification
  and in the HyperIsland of Xiaomi phones
- New first-run pages, and the app in English, Spanish, Portuguese, Russian,
  Nepali, Hindi and Arabic
- All Settings pages are new: playback, lyrics, local library, downloads,
  files and folders, metadata, lock screen, notifications and widgets, storage
  and logs
- A new profile with listening tags, statistics and a yearly Rewind
- Search shows moving covers to discover, and can show results as a stack of
  covers
- New lyrics engine: more sources, translation, romanization, and lyrics on
  the lock screen
- Scrobbling to ListenBrainz and Libre.fm

### Changed

- Material is the look of new installs. An updated app keeps the look it had.
- The prompt for a new version downloads it inside the app instead of opening
  the release page. Updating to this version still goes through the browser.

### Fixed

- Shuffle on an album or playlist played in order until the music paused.
- Reading a FLAC file for analysis, loudness or conversion never ended.
- FLAC files with short frame headers were read as silence by FFmpeg.
- The app closed itself when the screen came on with the lyrics open.
- A backup lost eight switches when it was restored.
- A deleted download could not be downloaded again.
- The covers in Search were rebuilt on every frame while the keyboard closed.
- More, with causes and checks, in `QA_REPORT.md`.

## 2.4.1 (build 36) - 2026-12-29

Passes the automated checks and was installed on a phone before publishing.
Both APKs carry version code `2036`.

### Changed

- When a provider's download service answers with a server error, such as
  `HTTP 502`, the app and the notification say that the service isn't working
  right now and to try later or choose another provider.

## 2.4.0 (build 35) - 2026-12-29

Passes the automated checks; not run on a phone before publishing. Both APKs
carry version code `2035`. There was no public 2.3.2; its changes are here.

### Removed

- AutoMix, with its settings and its button in the queue. Each song plays to
  its end, then the next one starts. Settings kept from it, also in older
  backups, are ignored.

### Fixed

- Download verification, for the `HTTP 403: Forbidden` after pasting the
  code. It has not been confirmed with a real verification yet.
  - The generated `install_id` is saved to `signed_session.json` before
    `/bootstrap` is called, so `/session/exchange` sends the same installation
    ID instead of a new random one on every attempt.
  - The `install_id` is kept when a signed session is cleared.

## 2.3.1 (build 33) - 2026-12-29

Pre-release bringing interactive download verification back on top of 2.3.0,
fixing the issues that prevented the verification prompt from opening and
completing in 2.2.1. Both APKs carry version code `2033`.

### Fixed

- Signed-session download verification (Amazon, Beatport, Deezer, Qobuz and
  Tidal):
  - When a provider returns a verification challenge URL, NocTune now surfaces
    `VERIFY_REQUIRED` properly instead of failing with the unsupported-verification
    message, and opens the verification dialog.
  - The verification dialog no longer hangs after confirming or receiving a
    callback: it exchanges the grant first, shows any server error inline so you
    can retry, and closes automatically once the session is saved.
  - Supports both automatic `noctune://session-grant` callbacks (when accepted
    by the provider gateway) and pasting the `grant=...` text or code shown by
    the verification page's Copy button, plus a Copy link button.
  - Reuses an active challenge for 3 minutes instead of requesting a new one on
    each step, checks stored session expiry, and fetches a fresh challenge when
    an existing session receives HTTP 428.

## 2.3.0 (build 32) - 2026-12-29

The top of Home and the pages behind it, and corrections to 2.2.1. The cards,
a mix and an online album were checked on a phone; online playlists, playing
from them, the suggestions and the download message on an emulator. Both APKs
carry version code `2032`.

### Added

- Home: Top Picks for You also has playlists and albums from the online
  sources that have a front page, chosen anew each day. The last ones stay
  while no source answers, and the rest of Home does not wait for them.
- Online playlists open on their own page, to play, shuffle, download or
  share, and are found by Search.
- Album and playlist pages suggest songs like the ones on them, where an
  online source can. An album also shows its year and length at its end, more
  by the artist, and albums of the same genre.

### Changed

- Mixes and online playlists have their covers across the top of the page.
  They and albums take the colour of the cover.
- Songs of an album show their length, and an album has a share button.
  Finding a song in it moved into its menu.

### Removed

- The download verification of 2.2.1, which never worked. A download from a
  provider that asks for one (such as Tidal, Qobuz, Deezer, Amazon or
  Beatport) says so and suggests another provider, as in 2.2.0.

### Fixed

- The checksums a repository lists are also used when its link is pasted.
- A cut-off extension package is refused. The ZIP check of 2.2.1 let damaged
  files through; they were only caught while unpacking, which still happens.
- The arm64 APK no longer holds parts for other kinds of phone.

## 2.2.1 (build 30) - 2026-12-29

Download verification for signed-session providers and package integrity checks.
Both APKs carry version code `2030`.

### Added

- Interactive verification for Amazon, Beatport, Deezer, Qobuz and Tidal
  downloads: a challenge link opens in the browser and its session-grant
  callback is exchanged for a signed session, then the download continues.
- SHA-256 verification for extension downloads from the unified registry and
  user repositories, plus ZIP CRC checks on installed packages.

## 2.2.0 (build 29) - 2026-12-29

The whole app has a new look, with many new functions. Published at the
owner's request. The owner confirmed Search, Recently Played with online songs,
Identify Song and the download messages on a phone. The home-screen widget,
playing on when headphones connect, backups to a folder, AutoMix and volume
levelling pass the automated tests but are not yet confirmed on a device. Both
APKs carry version code `2029`.

### Added

- Home with Top Picks for You, daily mixes, Recently Played (songs played
  online included), Quick play and pins, and Edit Home to arrange it.
- A full player that grows out of the mini-player, with lyrics and the queue
  opening in place, and the line being sung under the artist.
- Autoplay that learns from your listening, a sleep timer, speed and pitch,
  volume levelling, a volume for each song, and AutoMix.
- Smart playlists, reading playlist files, a wishlist, pinned items, and
  editing a song's details, cover and loudness tags.
- Identify Song, which names music playing nearby. It asks for the microphone
  when first used and sends a fingerprint of the sound, not the recording.
- Rewind and listening statistics by month and year.
- Audio info with a spectrum and lossless check, lyric cards, and a cover
  viewer.
- Links pasted into Search, and playlists among the results.
- Extension repositories of your own, the status of each extension's services,
  and what an extension says it uses.
- A home-screen widget, backups by hand or automatic, a size for the
  interface, and playing on when headphones connect.

### Changed

- The bottom bar has Home, Library, Repo and Search; Settings opens from the
  profile picture. Downloads are in the Library.
- Settings is searchable and has a page for each subject.
- Inter replaces Google Sans Flex.
- A download that fails says why in plain words, also when a provider needs a
  verification NocTune does not support.

### Removed

- The Home hero, its counts and the List card.

## 2.1.1 (build 28) - 2026-11-24

Bug-fix update fixing YouTube Music search results using LastWave-Native's
InnerTube search parser and adding the independent Download Extension Selector
so you can search with YouTube Music (or any provider) and select any enabled
download extension (`Deezer`, `Tidal`, `Qobuz`, `JioSaavn`, `YouTube Music`,
`SoundCloud`, `Amazon Music`, `Beatport`, or custom Mornye extensions) to
perform the download. Both the universal APK and `arm64-v8a` APK share build
version code `2028`.

### Fixed & Improved

- Fixed YouTube Music (`ytmusic-spotiflac` / `ytmusic`) search results not
  displaying by routing YouTube Music search, album, and artist lookups through
  LastWave-Native's InnerTube search engine with top-result card parsing
  (`musicCardShelfRenderer`), high-resolution square album artwork
  (`=w544-h544-l90-rj`), unfiltered + visitor-data retry, and standard YouTube
  web search fallback.
- Added the **Download Extension Selector** in the download bottom sheet so
  search provider and download provider are independently selectable
  (`Search Provider → Search Results → Select Track → Download Button → Download Extension Selector → Selected Extension → Actual Download`).

## 2.1.0 (build 27) - 2026-11-24

Published at the owner's request. All 14 Mornye extensions are pre-installed in
the app out of the box with their service icons and one-tap updates from the
official Mornye Unified Registry (`registry-unified.json`). Both the universal
APK (`arm64-v8a`, `armeabi-v7a`, `x86_64`) and the `arm64-v8a` APK share build
version code `2027` so either APK installs cleanly on all Android phones.

### Added

- All 14 Mornye extensions (`Deezer`, `Tidal`, `Qobuz`, `JioSaavn`,
  `YouTube Music`, `SoundCloud`, `Amazon Music`, `Beatport`, `Spotify Web`,
  `Apple Music`, `Bugs Music`, `Melon Music`, `Genie Music`, `Jellyfin`) are
  now pre-installed out of the box and displayed immediately with their
  provider icons in **Settings › Extensions** and in the download format
  picker.
- Built-in **Mornye Extension Updater** in **Settings › Extensions**: checks
  the official `Mornye-Extension` unified registry for newer extension versions
  and lets you update individual extensions or all extensions in place with one
  tap while preserving your enabled state and settings.

## 2.0.0 (build 26) - 2026-11-24

Major 2.0.0 release combining app-wide fluid motion, LastWave-Native online
streaming & Home discovery shelves, bundled Mornye download extensions, and
automatic update checks on every launch. Both the universal APK
(`arm64-v8a`, `armeabi-v7a`, `x86_64`) and the `arm64-v8a` APK share build
version code `2026` automatically in Gradle so either APK installs cleanly on
all phones without version-code downgrade errors.

### Added

- Motion across the app: album covers grow from a row into the album,
  playlist and artist pages; play/pause morphs between its two
  shapes; buttons spring when pressed; queue rows lift, reorder and slide
  away; the player fades between songs; list rows come in
  one after another the first time a page loads; Library and Search bounce
  at the ends of a scroll.
- The app now asks GitHub for a newer release every time it opens (it used
  to reuse an answer for up to 12 hours), falling back to the last answer
  when offline. Settings › About › Check for updates asks on demand.
- A close-lyrics button at the bottom left of the lyrics view, within thumb
  reach (the lyrics button, lit), so you no longer have to reach for the back
  arrow at the top. It stays in fullscreen lyrics too.

### Fixed

- Update checks were off in 1.16.0, whose APK was built without the update
  address. The address now defaults to NocTune's GitHub releases, so every
  build checks for updates.
- Settings rows centre their icon, text and switch, and the section
  headings line up with the icons (they sat at the top of each row before).
- The provider and mood chips on Home scroll to the edge of the screen
  instead of being cut off at the page margin, like the chips in Library
  and Search.

## 1.16.0 (build 25) - 2026-11-24

Published at the owner's request. The automated checks pass, with and
without Impeller. Both the universal APK and the arm64-v8a APK share build
version code 2025 so either one can be installed over earlier arm64-v8a or
universal releases without a version-code downgrade error.

### Added

- Separate, distinct **Play** and **Download** buttons on every online/extension
  search result, album track row, and artist track row so tapping Play
  immediately streams the track while tapping Download opens the Mornye-style
  extension & format/quality mode picker (`Deezer`, `Tidal`, `Qobuz`,
  `JioSaavn`, `YouTube Music`, `SoundCloud`, `Amazon Music`, `Beatport` with
  `FLAC`, `Hi-Res FLAC`, `24-Bit Max`, `AAC 320 kbps`, `M4A`, `Opus`) without
  switching providers in the middle.
- Bundled all Mornye `.sflx` extensions directly in app assets and auto-unpacked
  them on startup so all Mornye download & metadata providers are available
  out-of-the-box on Android 13+.
- Upgraded the Home screen discovery engine with **LastWave-Native** logic and
  providers: dynamic YouTube Music mood/activity filter chips (*Relax*,
  *Energize*, *Workout*, *Focus*, *Commute*), provider switcher pills, and four
  personalized shelves (**Discover for you**, **Because you listen to …**,
  **Fresh finds**, and **Trending online**) powered by `/youtubei/v1/next`
  watch-next radio graph and local listening affinity.
- Full online play queue support so the **Next** and **Previous** buttons (in
  the mini-player, full-screen player, queue sheet, and system media controls)
  advance seamlessly across online search results, album tracks, artist top
  songs, and Home suggestions via lazy on-demand stream resolution, with online
  audio format badges, seek bar scrubbing, and a direct download button on Now
  Playing.

### Fixed

- Fixed online playback on Android 9+ by enabling loopback cleartext HTTP for
  `LocalYtStreamProxy` (`127.0.0.1`), porting LastWave-Native's per-client
  InnerTube player keys, consent cookies, visitorData bootstrap, and 1 MiB auth
  boundary stream probing.
- Added public lossless FLAC mirror fallbacks for Deezer (`/dl/dzr`), Tidal
  (`/dl/tid`), and Qobuz (`/dl/qbz`) signed session downloads so lossless FLAC
  downloads succeed even when `api.zarz.moe/v2` requires interactive Turnstile
  verification.

## 1.15.0 (build 24) - 2026-11-23

Published at the owner's request. The automated checks pass, with and
without Impeller. Both the universal APK and the arm64-v8a APK share build
version code 2024 so either one can be installed over earlier arm64-v8a or
universal releases without a version-code downgrade error.

### Added

- Online streaming playback (`resolveStream`): tapping any extension song in
  Search, on an Album or Artist page, or in Home's **Suggested for you**
  shelf immediately streams and plays the track in NocTune's player, while
  the download button opens the Mornye-style format & service picker.
- Spotify / LastWave-style **Choose artists & genres you like** picker and
  **Suggested for you** online song shelf on the Home screen, preserving
  NocTune's existing UI layout and `HomeShelf` cards.
- Extension selector moved into the search bar's leading search icon
  dropdown menu instead of a horizontal slider.
- Automatic fallback to other enabled providers when a search or download
  provider fails, plus up to 50 songs returned when searching an artist or
  browsing an artist page.
- Live Android system notification with a 0%–100% progress bar during
  extension downloads.

## 1.14.0 (build 23) - 2026-11-23

Published at the owner's request. The automated checks pass, with and
without Impeller. Both the universal APK and the arm64-v8a APK share build
version code 2023 so either one can be installed over earlier arm64-v8a or
universal releases without a version-code downgrade error.

### Added

- Mornye-style **Download Format & Service Picker** sheet before downloading
  any track or album, allowing selection of the download extension (`Deezer`,
  `JioSaavn`, `YouTube Music`, `SoundCloud`, `Qobuz`, `Tidal`, etc.) and
  audio format / quality (`FLAC Lossless`, `Hi-Res FLAC`, `AAC 320 kbps`,
  `M4A / Opus`, etc.).
- Album cover artwork previews on every extension search result, album page,
  artist page, and download queue entry.
- Automatic cover image download (`.cover.jpg`), metadata sidecar
  (`.meta.json`), native FLAC Vorbis comment & `PICTURE` block embedding,
  and synced `.lrc` lyrics fetching (via enabled lyrics extensions and
  LRCLib fallback) whenever an extension downloads a track.

## 1.13.0 (build 22) - 2026-11-23

Published at the owner's request. The automated checks pass, with and
without Impeller. Both the universal APK and the arm64-v8a APK share build
version code 2022 so either one can be installed over earlier arm64-v8a or
universal releases without a version-code downgrade error.

### Added

- Mornye-style Search category filter chips (`All`, `Songs`, `Albums`,
  `Artists`) and extension source selector chips (`Deezer`, `JioSaavn`,
  `YouTube Music`, `SoundCloud`, `Qobuz`, `Tidal`, `Apple Music`,
  `Spotify Web`, `Amazon Music`, `All extensions`, `Library only`).
- Extension album and artist detail pages (`getAlbum` / `getArtist`) to
  browse and download full albums or individual tracks into the library.
- Dedicated **Download queue** page accessible from the Search bar and from
  Settings › Library › Extensions to view in-progress, failed (with retry),
  and completed extension downloads.
- Fast single-provider search by default, compiled Rhino JS caching, typing
  debounce, and parallel multi-extension search.

## 1.12.0 (build 21) - 2026-11-23

Published at the owner's request. The automated checks pass, with and
without Impeller. Both the universal APK and the arm64-v8a APK share build
version code 2021 so either one can be installed over earlier arm64-v8a or
universal releases without a version-code downgrade error.

### Added

- Mornye / SpotiFLAC extension support (`.spotiflac-ext`, `.sflx`,
  `.mornye-ext`), managed under Settings › Library › Extensions. Extensions
  on the device (in `Download/`, `Documents/` or `Music/`) are discovered on
  launch or can be picked from a file or repository URL, switched on or off,
  configured, and ordered by priority.
- When search or download extensions are active, Search lists extension
  matches (and tracks resolved from pasted links) under the library's own
  matches, and downloads them into the library. With no extensions active,
  Search stays library-only.
- When a track has no imported, `.lrc` or embedded lyrics on the device and
  a lyrics extension is active, lyrics are fetched through the extension and
  saved locally for offline playback.

## 1.11.0 (build 20) - 2026-11-22

Published at the owner's request. The automated checks pass, with and
without Impeller. This build has not been run on a phone: the phone did
not show the USB debugging authorisation prompt when it was published.

### Removed

- Online search and everything that came with it: Jamendo, Audius, the
  Internet Archive, MusicBrainz's "Latest from" releases, streaming,
  downloads, and the "Search on Spotify" and "Search on YouTube Music"
  buttons. Search looks only through the library again, and Settings ›
  Online is gone.
- On the first launch after updating, songs downloaded through online
  search (the `Jamendo/`, `Audius/` and `Internet Archive/` folders in the
  app's music folder) are deleted from the device and the library, with
  their cached covers and the online settings. This happens once.

## 1.10.0 (build 19) - 2026-10-27

Published at the owner's request. The automated checks pass, with and
without Impeller. On the owner's phone, searching several sources at once,
Audius playing with the screen locked, and the Internet Archive page were
seen working while they were built, and a build with the artist releases
was installed. The release page, the Jamendo download, the Spotify and
YouTube Music buttons and the Settings switches have not been tried on a
phone.

### Added

- Search: when the words name an artist, "Latest from <artist>" lists
  their newest albums, EPs and singles from MusicBrainz, the open music
  database, newest first, with covers from the Cover Art Archive.
  Compilations, live albums, remixes and demos are left out. A release
  opens to its own page: cover, date, Spotify and YouTube Music buttons,
  and the songs of an official edition. Songs already in the library
  (matched by title and artist, ignoring capitals, punctuation and
  "(feat. …)") are marked and play from the page, with "Play the songs
  you have"; any other song opens in Spotify or YouTube Music. MusicBrainz
  has no audio. Follows the "Search online music" switch; it is left out
  when MusicBrainz is busy or can't be reached.
- Search also finds music on Audius and the Internet Archive, beside
  Jamendo, in one "Online" list under the library's matches: each
  source's first result, then each one's second, and so on, each row
  marked with its source. Each source loads and fails on its own, with
  its own line. Audius songs stream (and download where the artist allows
  it, saved as the type they uploaded, such as FLAC, in `Audius/`). An
  Internet Archive result is a show or album that opens to a page with its
  tracks, Play all, Download all and a download button per track, saved in
  `Internet Archive/<name> [<item id>]/`; the page also works offline once
  opened. Only Creative Commons and public-domain recordings and Live
  Music Archive shows that have MP3s are searched. Neither source needs a
  key. One source that can't be reached never stops the others' songs
  from playing.
- Downloaded MP3s whose ID3 tag is saved "unsynchronised" (as the Internet
  Archive saves them) have the tag rewritten in plain form, so the library
  reads their title, artist, album and cover instead of showing the file
  name.
- Search: "Search on Spotify" and "Search on YouTube Music" buttons open
  the same words in those apps (or their websites). No Spotify or YouTube
  API is used and nothing from them is shown in NocTune.
- Settings › Online: "Search online music" covers all sources, with a
  switch for each under it. Online search no longer needs a Jamendo
  client id; without one, Jamendo alone is left out.
- Search (the Search tab) also finds free, Creative Commons music on
  Jamendo, listed under the library's matches. A result streams when
  tapped, its cover saved to the artwork cache first so the player shows
  it. Its download button saves it to `Jamendo/` in the app's music folder,
  which the library scan reads, so it joins the library and plays offline.
  Without a connection the search shows the results saved from the last
  time the same words were searched (the last 20 searches are kept), marks
  those not downloaded as needing the internet and does not start them.
  Jamendo being offline, rate-limited or answering with an error is said in
  one line and never hides the library's matches. Only in builds made with
  a Jamendo client id (`--dart-define=NOCTUNE_JAMENDO_CLIENT_ID`); Settings
  › Online can switch it off.
- Home: "Mixed for you", up to 30 library songs picked on the device from
  the artists and genres played most, leaning to songs not played yet and
  favourites, leaving out what played in the last two days, at most three
  per artist, in an order that changes once a day.
- Settings › Audio, Android only: a Decoder choice (System or FFmpeg) and
  an Output sample rate (Original, 48, 96 or 192 kHz). FFmpeg 6.0 (LGPL,
  audio decoders only, built by `tool/build_ffmpeg_decoder.sh`) decodes
  inside NocTune; at the original rate it hands Android floating-point
  audio, so files that overshoot full scale are not clipped while
  decoding. A change applies at once: the song carries on from the same
  place, paused if it was paused, with the equaliser as it was. With the
  defaults playback is as before. `just_audio` is now a copy in
  `packages/just_audio`, changed only where its Android player is built.
- A splash screen: the NocTune icon on the app's dark or light background
  (following the phone's dark mode), with the same colour behind the first
  frame.
- After an update, the first launch shows "Updated to <version>" with what
  is new, once. A new installation gets the welcome instead.

### Changed

- Jamendo: a search that comes back empty is asked once more a second
  later, because Jamendo sometimes answers a search it can match with
  nothing. Saved searches now keep 20 per source; the earlier saved
  searches are cleared once.
- Updates: a copy of NocTune that has fallen three or more releases behind
  must update; the popup then offers only "Update now" and cannot be
  dismissed. One or two behind stays optional. It works from the release
  that brings it: older copies behave as before until they update once.
  The app now reads GitHub's five newest releases instead of only the
  latest, still in one request.

### Tests

- Jamendo: search and its errors (offline, timeout, rate limit, an error
  answer, an unreadable answer, tracks with nothing to play), the saved
  searches, streaming a result, playing a downloaded one online and
  offline, not starting one that needs the internet, and downloads that
  work, fail or are not allowed. The search page with library and Jamendo
  results together, a failing Jamendo, and offline.
- Audius and Internet Archive: searching (with recorded answers), which
  tracks and items are left out, file order and lengths, encoded
  addresses, and their failures. The mixed order, the saved searches per
  source, the switches, and the old saved searches being cleared. Download paths and names per source, an Audius FLAC saved as
  `.flac`, and Download all. The search page with several sources, one
  failing or unreachable, and the Spotify and YouTube Music buttons; the Archive page
  online, offline and failing; the Settings switches.
- The taste mix, the decoder settings and their rows, the what's-new rule.
- The release list is read (pre-releases left out) and the rule is checked
  at one, two and three releases behind, on the automatic check and the
  one started from Settings.
- MusicBrainz: finding the artist, newest first, what is left out, the
  fallback to older releases, the track list of an official edition, and
  failures. Matching release songs to the library. The search page's
  release list and the release page: playing a song you have, opening the
  release and a song elsewhere.

## 1.9.3 (build 18) - 2026-10-14

Published at the owner's request. The automated checks pass, with and
without Impeller, and the popups were looked at as rendered frames in both
themes. This build has not been run on a phone: the phone was not connected
when it was published.

### Changed

- The welcome popup, the update popup and the delete-song and
  clear-history questions use the app's own buttons: the main action is
  the solid pill of the Play button, the other the glass pill of Shuffle,
  and the delete actions a pill in the theme's error colour. The popup's
  corners match the Settings cards.
- Settings › About: "Developed by Nischal Pandey" has a line saying what
  NocTune is.
- README: what the app does, new screenshots (with the Library and the
  Home table), and the release steps as they are now.

### Tests

- The delete-song tests press the new pill button.

## 1.9.2 (build 17) - 2026-10-14

Published at the owner's request. The automated checks pass, with and
without Impeller. Most of it was run on the owner's phone while it was
built (the Library header, the menus, the Home table, the player cover
and the light player); the last changes (the cover drawn at the screen's
width, Equaliser alignment, the Devanagari and "v1:" lyrics fixes, and
Settings titles level with the tops of their icons) were installed on the
phone but not yet looked at there.

### Changed

- Library: the title "Your library" is at the top of the page. Under it
  the buttons say what they do: a wide Search, with Scan and Sort on its
  right, each a glass pill with its icon and a word. Import is no longer
  among them; it is still offered when the library is empty.
- Menus (the Favourites and playlist "⋯" menu with Change cover, and the
  Library's Sort menu) look like the Home list's menu: a rounded solid
  panel in the theme's colours. The Favourites and playlist items have
  icons.
- Home: the List card is a table. Column headings (#, Song, Played or
  Plays) sit over numbered rows; Recent shows the time each song was
  played, with "3×" under it for repeats that day, and the other lists
  their play counts, albums and artists included. The card is about
  seven rows tall and scrolls by itself, so the page no longer grows
  with every song played.
- Player: the cover is no longer enlarged. It still runs from the top of
  the screen and fades into the backdrop, but it is drawn at the
  screen's width, so none of its sides is cut off.
- Player and lyrics follow the app's theme. In the light theme the
  washes over the cover are white, text and icons near black, and the
  glass buttons frosted white; the dark theme is unchanged.
- Lyrics: the "LINE SYNC • Embedded in the audio file" label is gone.
- Settings: the title, the section headings and the cards share one left
  edge, and the title matches the Library's. Every row's title starts
  level with the top of its icon, switches sit on the title's line,
  sliders run the width of the text, and all controls end on the same
  right edge.
- Equaliser: the switch ends where the preamp figure does, the preamp
  slider runs the width of the text, and the buttons start on the
  cards' text edge.
- Library: the sort order of the tracks and the tab last open (Tracks,
  Albums, Artists, Playlists, Genres or Folders) are kept when the app
  is closed. A first launch opens on Tracks by title, as before.

### Fixed

- Home: the plays number and the other numbers on the statistics card
  show their saved value when the card appears. They used to count up
  from zero every time the app opened, which looked like the total was
  climbing. A new play while the card is showing still counts up.
- Pressing play on the song brought back from the last session carries
  on that play instead of counting a new one, when the last session had
  stopped partway through it.
- Listening time adds only the time actually listened. Skipping a
  3-minute song after 40 seconds adds 40 seconds; time spent paused is
  not counted, and pausing and resuming adds each stretch once. It used
  to add every play at the song's full length.
- Lyrics: a dimmed line in Devanagari (Nepali, Hindi) no longer shows
  lighter seams along the top line where letters join; dimmed lines are
  drawn solid and faded as a whole.
- Lyrics: duet lyrics that mark each line's singer with "v1:", "v2:" and
  so on (converted from Apple Music) no longer show those marks.

### Database

- Schema 5 adds the listening time of each track. The total from before
  the update was only an estimate (every play at full length); it is
  kept as the starting amount, so nothing drops on update. Clearing the
  listening history also clears it.

### Tests

- The recorder is checked for skips, pausing, cued-up tracks and the
  resumed song; the repository and the upgrade from schema 4 for the new
  listening time; the statistics card for showing its number at once;
  the Library for its title above labelled buttons and for remembering
  its sort order and tab; the lyrics reader for dropping "v1:" marks.

## 1.9.1 (build 16) - 2026-10-11

Published at the owner's request. The automated checks pass and the list
was looked at as a rendered frame; this build has not been run on a phone.

### Changed

- Library: the round button on the row of the song loaded in the player
  now pauses it, and carries on from where it stopped when it is paused.
  It shows a pause or a play sign to match. It used to start the song
  again from the beginning, which a tap on the row itself still does.
  The buttons on the other rows are unchanged.

### Tests

- The button is checked to show the right sign, to pause while playing
  and to resume while paused without starting the song again.

## 1.9.0 (build 15) - 2026-10-11

Published at the owner's request before deleting was tried on a phone. The
automated checks pass; the Android part that asks the system to remove a
file has not been run on a device.

### Added

- Delete a song. "Delete from device" is the last entry in a song's menu
  (press and hold a song in a list, or the menu in the player). NocTune asks
  first. For a file in shared storage Android then asks once more itself and
  does the removing. The song also leaves the library, its playlists, the
  favourites and the queue.
- Duplicates page: a delete button beside each copy.

### Changed

- The Duplicates page no longer says NocTune never deletes files.

### Known issues

- Deleting a file in shared storage needs Android 11 or later. On older
  versions NocTune says so and deletes nothing. Files NocTune imported
  itself can be deleted on any version.
- Some AAC songs crackle when loud. One was measured against the FLAC of
  the same song from the same phone. It is a 96 kbit/s AAC track inside a
  video file, and decoded exactly it goes up to 20% over full scale in
  6,656 samples, where the FLAC never does. Android's AAC decoder hands
  over 16-bit sound, which cannot hold those peaks, and it does so before
  the equaliser and the preamp, so neither can undo it. Repairing that
  takes a decoder of NocTune's own, which is the larger job listed under
  1.8.0. Not fixed.
- Such files carry a moving picture that the player decodes and throws
  away, which costs battery. The audio plugin has no setting for that.

### Tests

- Deleting is covered by 4 new tests: it asks first, Cancel changes
  nothing, a yes removes the file, the library entry and the queue entry,
  and a refusal or a failure keeps the song and says why.

## 1.8.0 (build 14) - 2026-10-11

Run on the owner's phone before release. The phone's mixer showed the
equaliser, the loudness enhancer and the preamp each taking effect, the
shapes were heard to change the sound, and the crackle its speaker made at
high volume was mostly gone with "Small speaker" and a lowered preamp.

### Added

- An equaliser, under Settings, Audio, Equaliser. It has a switch, a
  slider for each band the phone's own equaliser offers (five on most
  phones), ready-made shapes (Flat, Bass boost, Treble boost, Vocal, Rock,
  Pop, Jazz, Classical, Small speaker), shapes of your own saved under a
  name, and a preamp from -12 to +6 dB. Switched off, which is how it
  starts, nothing touches the sound. What you set is kept and applied
  again at launch.
- It uses Android's equaliser, which the player already had attached and
  switched off. A preamp below 0 turns the player's own level down; above
  0 it uses Android's loudness enhancer. The phone's own sound processing
  (Dolby, spatial sound) still comes after it.
- "Small speaker" takes the deepest band down and raises nothing, for
  a phone speaker that rattles when the volume is high.

### Changed

- Settings: the "Sound processing" line is now the Equaliser row, and
  says whether it is on and with which shape.

### Known issues

- Some AAC songs still crackle on the phone's speaker when the volume is
  high. Not yet looked into.
- The equaliser and the loudness enhancer have been run on one phone. A
  device that cannot create one of them would fail to load songs.

### Not done

- A choice of decoder was asked for together with the equaliser. It needs
  a modified copy of the audio plugin with FFmpeg inside the app, and it
  would not change how a FLAC file sounds: a lossless file decodes to the
  same samples whatever decodes it. Left for a later version if still
  wanted.

### Tests

- The shapes, storing and reading the settings, and the page's switch,
  sliders, shapes, saving and deleting are covered by 22 new tests.

## 1.7.1 (build 13) - 2026-10-11

Fixes what running 1.7.0 on the owner's phone showed. The cause was found
by timing frames on that phone with test builds, not by guessing. Build 13
was run on that phone, and the shade and the control centre are smooth
over the app again with music playing.

### Fixed

- With music playing, Home took more than the phone's whole frame time,
  which slowed the system's own animations over the app: the notification
  shade and the control centre moved as if the screen ran at a fraction of
  its 120 Hz. While music plays, the bars in the "Now playing" pill redraw
  the screen on every frame, and every one of those frames blurred the
  artwork again behind the search field and behind the pill. On the phone,
  18 to 31 frames in a hundred ran late; without those two blurs, 2 to 4,
  fewer than in 1.5.0. The pills now paint their glass without blurring
  what is behind them, and look the same over the dark scrim they sit on.
  The navigation bar that came in 1.6.0 added one more glass pass to each
  frame, which is what pushed an already heavy screen over the limit; with
  the blurs gone it costs nothing that can be measured, and it stays.
- That alone did not make the shade smooth (build 12, tried on the phone).
  While music played the app went on drawing a new frame on every tick of
  the screen even with the shade down over it, and the system had to draw
  each of those frames again behind its own blur. Now, while the app is
  not the one in front (under the notification shade or the control
  centre, behind a system dialog, unfocused in a split screen), its
  decoration holds still: the sound bars, the pulsing "Now Playing" pill,
  the seek bar's wave and the navigation bar. On the phone, over a page of
  the app that was holding still, the system drew about a quarter more
  frames of its own in the same time than over Home in motion. Lyrics keep
  moving, because their motion is the content.

### Changed

- The active tab in the navigation bar takes the app's accent colour,
  which follows the cover art while "Match the cover art" is on, in place
  of a red of its own.

### Tests

- Home's hero is checked to hold no backdrop blur while its bars move,
  and the bar's active colour is checked against the accent.
- Home and the player are checked to ask for no frames while the app is
  covered, and to carry on when it is back in front.

## 1.7.0 (build 11) - 2026-10-11

Published as a normal release at the owner's request. Version 1.6.0 was run
on the owner's phone and this release answers what was seen and asked for
there; this build itself has not yet been run on a phone.

### Added

- Favourites have a page of their own, in the album design: their covers,
  how many tracks there are and how long they run, Play and Shuffle. It
  opens from the Favourites chip in the library and from "See all" on
  Home. From its menu a picture of your own can be set as its cover, and
  removed again.
- Playlists are albums of your own making. A playlist's menu has "Add
  tracks", which lists the whole library with a search and lets many
  tracks be ticked at once, and "Change cover" and "Remove cover" for a
  picture of your own. A new playlist opens straight away, ready to be
  filled, and the library lists playlists by their covers.
- The library has a search of its own: a round button opens a field at
  the top, and matching tracks take the place of the list as you type.
  Back closes it.
- The Search page remembers the last ten searches and lists them while
  the field is empty. A tap runs one again, and Clear empties the list. A
  search is remembered when it is sent from the keyboard or one of its
  results is played, not on every letter.

### Changed

- Library: a new look. Round glass buttons at the top for searching,
  importing, rescanning and sorting, "Your library" under them, the
  sections as pills with the chosen one filled in the accent colour, and
  each track row ending in its length and a round play button. A track's
  menu is now a press and hold on its row.
- Album, artist, genre, folder, playlist and favourites pages take their
  colour from the main colour of the cover in front, deep in the dark
  theme and pale in the light one, in place of a blur of the cover that
  was barely visible behind dark covers. With only two covers, the second
  no longer leans out on one side alone.
- A page opened from Home, such as an album from the shelf, keeps the
  navigation bar and the mini-player, as pages opened from the library
  do. Back closes it first.
- Opening and closing the player move on springs that never pass their
  end: quick away and a long, soft arrival, about 0.55 s to open and 0.5 s
  to close, where they were 0.42 s and 0.3 s on fixed curves. Let go while
  it is being dragged, it carries on at the speed the finger gave it.

### Fixed

- Lyrics: the lit words stood about a pixel below the dim words under
  them. The dim copy is laid out for the app's language and the lit copy
  was not, and in the app's typeface that moves the letters. Both are now
  laid out the same way.

### Data

- The library database moves to version 4: a playlist can hold a cover.
  Existing playlists, tracks, favourites and history are kept. Covers you
  choose are copied into the app's own storage.

### Tests

- The lit copy of a lyric line is checked, letter for letter, against
  the dim copy in the app's typeface, theme and language.
- The favourites page, covers chosen and removed, tracks ticked into a
  playlist, the library's search and play buttons, the search history,
  and an album opened from Home keeping the navigation bar.
- The upgrade of a version 3 library.

## 1.6.0 (build 10) - 2026-10-11

Published as a normal release at the owner's request; not yet run on a
phone. The Library pages follow a design picture the owner supplied, and
the bottom bar's tabs are set up as in another app of the owner's.

### Changed

- Library: the page for a playlist, album, artist, genre or folder is new.
  Its covers are fanned out at the top, the first track's in front and up
  to two more leaning out from behind it, over a wash of that cover's
  colours that fades into the page. Under them are the name, how many
  tracks there are and how long they run, and two buttons: Play, which
  starts the list in order, and Shuffle. The whole page scrolls as one
  list, and the way back and a playlist's menu stay at the top as glass
  buttons.
- Bottom bar: on glass, the selection rests as a flat pill and travels
  between tabs as a lens that bends the bar under it, on a spring. Holding
  a tab picks the lens up so it can be slid along the bar. The fold on
  scroll, the order of the tabs, the mini-player and the glass clarity
  setting are as they were.
- Bottom bar: its labels stop growing at one and a half times the normal
  text size, because the glass capsule has a fixed height.
- Opening the player: it grows out of the mini-player, upwards and
  downwards until it fills the screen, and the tabs move down just under
  its lower edge instead of being covered. Closing it, by its button, the
  back key or a swipe down, shrinks it back into the mini-player. With
  reduced motion it fades in and nothing moves. The player itself is
  unchanged.

### Tests

- The player's opening is checked frame by frame: it starts as the
  mini-player's own rectangle with the tabs where they were, its top only
  rises and its bottom only falls, no edge crosses the screen in a single
  frame, and the tabs stay under its lower edge throughout.
- The Library page: its details line, Play and Shuffle, the covers it fans
  out, a playlist's menu, an empty playlist, and its layout on a small
  phone, with large text, in landscape and on a tablet.

## 1.5.0 (build 9) - 2026-10-11

Published as a normal release at the owner's request; not yet run on a
phone. The lyric motion was tuned against a screen recording the owner
supplied of the motion wanted, measured line by line and frame by frame.

### Changed

- Lyrics, moving to the next line: the list is carried there by a spring
  instead of a 900 ms glide. It is quick away, about half way after 150 ms
  and at rest within 600 ms, and it never overshoots. A line that arrives
  while the list is still moving sets the spring off at the speed the list
  already has.
- Lyrics: the lines below the new one trail behind the list and catch up
  one after another, the further down the later. They are never pushed
  down first: each simply rises on a softer spring.
- Lyrics: a line now brightens or dims in 320 ms (it was 700), and grows or
  shrinks on a spring with a slight overshoot.
- Lyrics: lines away from the one being sung are out of focus again, more
  so the further away. Each is blurred once and kept as a picture, and a
  change of focus fades one picture over another, so no blur is worked out
  on each frame. The lines come into focus while the list is moved by
  hand. Devices short of memory keep every line sharp.
- The word-by-word fill is as it was.
- Bottom bar: the selection travels to a tab on a spring that passes it by
  a touch and settles, and the glass lens springs up under the finger and
  settles back when let go.
- Settings: the theme is chosen with the same glass selector as the
  navigation bar, by a tap or by sliding across it. The switches are
  iOS-style: the thumb stretches under the finger and can be dragged.

### Tests

- A line change is checked frame by frame: no line moves more than a few
  pixels between frames, none moves backwards, the lower lines trail and
  then catch up, and a line arriving mid-move does not stop the list.

## 1.4.1 (build 8) - 2026-10-11

Published as a normal release at the owner's request; not yet run on a
phone.

### Fixed

- Lyrics: on every line change, the new line and the six below it were
  pushed down by 8 to 26 px in a single frame and then eased back. That
  jump is gone. A test now fails if any line moves more than a few pixels
  between two frames.
- Lyrics: a line that arrives while the list is still gliding to the one
  before no longer stops the list and starts it again. The glide carries on
  at the speed it had.
- Bottom bar: the grey pill is back under the selected tab. It gives way to
  the glass selector while the selection moves (a tap, a slide, or a page
  changed from elsewhere) and returns once the selection has stopped, so
  the two are never shown together. A quick tap keeps the glass for the
  whole trip instead of dropping it when the finger lifts.
- Bottom bar: it parts and closes on the same clock as the mini-player
  above it. In 1.4.0 the halves had reached the sides when the mini-player
  was 60% of the way down, and only began to fill in again after it had
  risen 40%.

### Changed

- Player: the blurred backdrop is drawn once for each cover and kept as a
  picture, instead of being blurred again on every frame the lyrics or the
  seek bar repaint.
- Lyrics: every line, the word fill and the seek bar are their own layers,
  so the fill redraws nothing but itself. While a line changes size it is
  scaled as a picture, so its letters are not drawn afresh at a new size on
  each frame; at rest it is text again.
- The buttons over the lyrics no longer blur the backdrop a second time,
  and the three over the cover share one blur.

### Tests

- The suite also passes with `flutter test --enable-impeller`, the renderer
  phones use. That run includes the glass selector, which the default test
  renderer cannot draw.

## 1.4.0 (build 7) - 2026-10-10

Published as a normal release at the owner's request; not yet run on a
phone.

### Added

- Home: typing in the search field shows the results on the home screen
  itself, in place of the feed, until the search is closed. Back closes it.
- Home: a shelf of the newest albums and a shelf of favourites, before the
  play statistics. Tapping an album opens it; tapping a favourite plays the
  favourites from there.
- The Search page opens with the keyboard up.

### Changed

- Bottom bar: the glass selector is back and the grey pill behind it is
  gone. 1.3.2 had removed the wrong one of the two.
- Folding the bar: it parts in the middle and each half draws back into the
  round button at its side, with the mini-player coming down over it.
  Unfolding fills it back in from the sides. Nothing fades through the page
  any more.
- Lyrics: when the line changes, only the lines near it are redrawn instead
  of the whole song, and the per-line blur is gone, so the change costs far
  less. The scroll and the easing are slower.
- One typeface on every screen, at its regular width, including the bottom
  bar. Pages share one left edge, and the pills and round buttons on Home
  are a little smaller.
- Light theme: cards, pills and menus on Home are white glass with a thin
  rim. Status and navigation bar icons are dark on light pages and light
  over the hero and the player. The hero's buttons keep their dark glass.

## 1.3.2 (build 6) - 2026-10-10

Published as a normal release at the owner's request; not yet run on a
phone.

### Changed

- Lyrics light up word by word instead of the whole line turning white at
  once, with a soft edge that moves across the word being sung. When a file
  times each word, those times are used and the view says "WORD SYNC". Most
  files only time whole lines ("LINE SYNC"); for those the line's time is
  shared between its words by length, which is an even sweep and not
  knowledge of when each word is sung.
- Lyric lines change over more slowly and smoothly: the scroll, the
  enlargement, the dimming and the blur all ease in and out without a snap.
  The fill itself moves on every frame.
- Folding the bottom bar no longer wipes the tabs away from the top. They
  fade out where they are while the two icons glide to the sides, and the
  fold takes a little longer.
- The app asks the phone for its fastest screen refresh rate, so motion can
  run at 90 or 120 Hz where the screen supports it.

### Fixed

- The selected tab in the bottom bar had a second, larger glass outline
  sitting off-centre around it, which swelled further when touched. It is
  gone; the selection is a single pill.

## 1.3.1 (build 5) - 2026-10-10

Published as a normal release at the owner's request; not yet run on a
phone.

### Changed

- The bottom bar now reads Home, Library, Search, Settings: Search and
  Settings swapped places. Settings, being last, is also the button the bar
  keeps on its right when it folds.

## 1.3.0 (build 4) - 2026-10-10

Published as a normal release at the owner's request. It passes the automated
checks and was reviewed as rendered screens; it has not yet been run on a
phone.

### Changed

- Navigation: Settings is in the bottom bar again, so the bar reads Home,
  Library, Settings, Search. Each tab is built the first time it is opened
  and keeps its place afterwards.
- Player: rebuilt. The cover fills the top of the screen edge to edge and
  melts into a blurred, darkened copy of itself; below it are the title and
  artist, the seek bar, previous / play / next with a wide labelled play
  button, and a row with shuffle, the audio quality and repeat. The player is
  always dark. The queue opens from the top bar.
- The lossless and Dolby Atmos labels moved into the quality pill of that
  row, which now also names the format, for example `FLAC 24/96`. The rules
  for when they appear are unchanged.
- Mini-player: taller, with a larger cover and room around it. A title or
  artist too long for the bar scrolls past instead of being cut off.
- The navigation bar's glass is more frosted, so lists passing behind it no
  longer clash with its labels. Settings > Appearance has a slider for it.
- Lyrics: the sync-offset button and the lyrics menu moved to the top bar.
- Settings: a Playback section with a switch between the wave seek bar and a
  plain thick one.
- Home and Settings cards share one set of corner radii, with inner panels
  rounded to match the card around them.

### Fixed

- Lyrics could light up a line late: the position was read five times a
  second. It is now read twenty times a second while lyrics are showing.
- Lyric files with several lines at one timestamp showed them as separate
  rows in an unpredictable order, only one of which ever lit up. They are now
  one row, in the file's order, and exact repeats are dropped.
- An untimed line directly under a timed one was thrown away; it is now kept
  as the rest of that line. Several empty gaps in a row count as one.
- The other lyric lines shifted slightly every time the active line changed.
- Lines other than the active one were dimmer than intended, a long active
  line could touch the edge of the screen, and a large system text size made
  lyrics oversized.
- The lyrics view built a blur layer for every line of the song; it now does
  so only for the lines near the one being sung.
- On screens with an empty library or no search results, the message and its
  buttons could sit behind the navigation bar.
- Covers are kept in the app's cache, and stayed missing if the phone cleared
  it. A track whose cover has gone is now read again at the next scan, which
  the app runs at launch.
- With very large text, the player's top bar clipped its title and the
  "Nothing is playing" message overflowed.

## 1.2.0 (build 3) - 2026-10-10

Published as a normal release at the owner's request. It passes the automated
checks and was reviewed as rendered screens; it has not yet been run on a
phone.

### Changed

- Navigation: the bottom bar is now a floating glass bar with Home, Library
  and Search. Its selection pill can be dragged between tabs, and while a
  page is scrolled down it folds into two round buttons either side of the
  mini-player. Settings opens as a page from the home screen instead of
  being a tab. A navigation rail replaces the bar only on desktop-width
  windows.
- Home: under the hero, a listening feed with the estimated listening time,
  a statistics card whose numbers count up, and a list that switches between
  Recent (grouped by day, with repeat counts), Most Played, Last 7 Days,
  Last 30 Days, Top Artists and Top Albums.
- Lyrics: a full view of its own, always dark. The line being sung is large,
  bright and sharp while the others recede; the view has a wave-shaped seek
  bar, previous / play / next, a text-size slider and a fullscreen mode.
- Settings: redesigned as grouped sections (appearance, lyrics, audio,
  notification, library, privacy, about).

### Added

- Play history: every play is logged, which is what the home lists are built
  from. Existing play counts are kept; the last play of each track is carried
  into the new log.
- Lyrics sync offset, saved per track, for files whose timestamps run early
  or late.
- Settings: lyrics text size, a switch for folding the navigation bar,
  "Check for updates", "Clear listening history" (asks first), the playback
  notification's permission, the version with its build number, and the
  open-source licences.
- The glass effect of the navigation bar adapts to the device: full on phones
  with 6 GB of memory or more, lighter on others.

### Notes

- Database schema 3 adds the play log. The upgrade is automatic and keeps
  everything.
- The navigation bar is open-source code used under the MIT licence; see
  THIRD_PARTY_NOTICES.md.
- Not included: lyrics downloaded from the internet, word-by-word lyric
  timing, an equalizer screen and a sleep timer.

## 1.1.0 (build 2) - 2026-10-10 - pre-release

### Added

- Bottom bar that folds its tabs away while a page is scrolled, leaving the
  mini-player between the current destination and search. Swiping the
  mini-player sideways stops playback and clears the queue.
- Home screen hero that shows "Now playing" with moving sound bars when the
  featured track is the one in the player, above library totals and a list
  that switches between recent, most played, recently added and favourites.
- Redesigned player with round frosted-glass buttons and a thicker seek bar
  showing time played and time left.
- Lyrics: from a file imported for a track, an `.lrc` file beside it, or
  lyrics embedded in its tags. Time-synced lyrics highlight the current line,
  follow playback and seek when a line is tapped. Text size is adjustable.
- Format labels above Play/Pause: LOSSLESS for files confirmed lossless by
  their contents, and Dolby Atmos for Atmos recordings on devices that report
  a decoder for them.
- Settings shows whether the device reports a Dolby Atmos decoder.

### Changed

- System back now leaves an opened album or playlist, then returns to Home,
  then asks for a second press before leaving the app.
- A `.flac` or `.wav` file is only described as FLAC or PCM when its contents
  confirm it.

### Data

- Local database schema 1 → 2, applied automatically on first launch. It adds
  a table for imported lyrics and records which version of the tag reader
  described each track. Nothing is removed. The first scan after updating
  re-reads every file once to apply the stricter format checks.

### Known issues

- Not yet run on a physical device; published as a pre-release for that
  reason.
- No iOS build: the build workflow could not run.
- Reading an `.lrc` file beside a track depends on Android allowing access to
  it; embedded and imported lyrics are unaffected.
- Dolby Atmos is never labelled on iOS, where the app cannot check for a
  decoder.

## 1.0.0 (build 1) - 2026-10-10

First release.

- Library scan of the device, file import, tags and artwork.
- Playback with queue, shuffle, repeat, background audio and system media
  controls.
- Library browsing, search, playlists and favourites.
- Accent colour taken from the cover art.
- First-run welcome and an update check against this repository's releases.
