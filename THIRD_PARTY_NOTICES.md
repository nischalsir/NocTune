# Third-party notices

NocTune includes the open-source software and typefaces below. Their licence
texts ship inside the app and are shown under Settings > About > Open-source
licences, together with the licences of the Flutter packages it is built
with.

## SpotiFLAC-Mobile

The floating glass navigation bar (the files in `lib/third_party/spotiflac/`
and `assets/shaders/mornye_selection_mask.frag`) is taken from
[SpotiFLAC-Mobile](https://github.com/zarzet/SpotiFLAC-Mobile) and used under
the MIT licence. Changes are limited to imports and the hooks that connect it
to this app.

```
MIT License

Copyright (c) 2026 zarzet

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Mornye

The daily mixes, the ranking behind them, the mix cards, the page and button
motion, the full player's layout, background, controls, queue, swipes and
menus, the way it grows out of the mini-player, the mini-player's moving
titles, the lyrics' motion, fades and countdown dots, the lyric line and the
lossless mark on the player, and the saved order of Home (the files in
`lib/third_party/mornye/`, `assets/images/lossless_mark.png` and
`assets/shaders/mornye_banner_silk.frag`), and Home's layout, the page that
arranges it and the text sizes (`home_layout_page.dart`, `home_picks.dart`,
`home_shelves.dart` and `top_picks_shelf.dart` in
`lib/features/home/`, and `lib/core/theme/mornye_text_theme.dart`), the
dialogs (`lib/core/widgets/noc_dialog.dart`), and the audio info sheet with
its analysis (`audio_info_sheet.dart` and the `analysis` folder in
`lib/features/playback/`, and on Android the `analysis` package,
`AudioAnalysisChannel.kt` and `AudioRouteChannel.kt`), and Settings' rows,
list, search, log and About card (`settings_screen.dart`,
`pages/logs_page.dart` and `pages/about_page.dart` in
`lib/features/settings/`), the Extensions pages (`extensions_screen.dart`,
`extension_detail_page.dart`, `extension_priority_page.dart`,
`extension_repo_screen.dart`, `extension_repositories.dart` and
`extension_repositories_page.dart` in `lib/features/extensions/`) and how they
check on an extension's services, song recognition with its fingerprint
(`lib/features/recognition/` and `test/recognition/music_signature_test.dart`),
the Library's
first page (`lib/features/library/library_screen.dart`), rows, fast scroller
and selection panel, the Rewind (`lib/third_party/mornye/rewind/` and
`lib/features/rewind/rewind.dart`), the Search page (`search_screen.dart`
and `search_results.dart` in `lib/features/search/`), autoplay, the sleep
timer, the volume levelling and the speed and pitch controls (`autoplay.dart`,
`sleep_timer.dart`, `sleep_timer_sheet.dart`, `volume_leveller.dart` and
`tempo_sheet.dart` in `lib/features/playback/`), the smart playlist editor
(`smart_playlist_editor.dart` and `smart_rule_sheet.dart` in
`lib/features/library/`), what autoplay learns, the songs' own volume
and tempo (`autoplay_learning.dart`, `gain_sheet.dart`, `song_bpm.dart` and
`bpm_controls.dart` in `lib/features/playback/`, and `autoplay_rows.dart` in
`lib/features/settings/pages/`), sharing, the cover viewer and the lyrics card
(`share.dart` and `cover_viewer.dart` in `lib/features/library/`, and
`lib/features/lyrics/lyrics_share_screen.dart`), the song info editor
(`lib/features/library/song_info_sheet.dart`), the reading of playlist files,
the home-screen widget (`lib/features/playback/player_widget.dart`, and on
Android the `widget` package with the `widget_*`, `ic_widget_*` and
`ic_notification_shuffle*` resources), playing on when headphones connect,
automatic backups, the animation speed, the messages on glass, and what is
pinned to Home
(`home_pins.dart` and `home_pins_shelf.dart` in `lib/features/home/`), the
online cards of Top Picks (`home_feed_picks.dart` in `lib/features/home/`),
and the coloured pages of albums, playlists and mixes with what follows their
songs (`lib/core/widgets/cover_surface.dart` and
`lib/features/library/collection_related.dart`), and the whole Material look
(`lib/third_party/mornye/material/`, the `material_*.dart` pages, the
`feed` folder, `search_sleeves.dart` and the `shelf` folder of the online
sources), the opening animation, the first-run pages and their pictures
(`assets/images/onboarding_covers.webp`,
`assets/images/extension_covers.webp`), the profile, statistics and song
details pages, the Settings pages and their pictures
(`lib/features/settings/`), the lyrics engines, romanization and lock-screen
lyrics (`lib/third_party/mornye/lyrics/`), the lock-screen player, scrobbling,
the notices, widgets and lock screen page on Android, the crash reports, the
choice of app icons, the finding of covers and artist pictures, the download
of new versions with its prompts, and part of the translations are taken
from [Mornye](https://github.com/zarzet/Mornye). Copyright 2026 zarzet. They are used under the GNU
Lesser General Public License version 3 only, and stay under it here. Each
file's header says what was changed. The licence texts are in
`lib/third_party/mornye/LICENSE` (LGPL) and `lib/third_party/mornye/COPYING`
(GPL), and together in `assets/licenses/Mornye-LGPL-3.0.txt`.

## Inter

`assets/fonts/InterVariable.ttf`, the typeface of the app.
Copyright (c) 2016 The Inter Project Authors. SIL Open Font License 1.1;
full text in `assets/licenses/Inter-OFL.txt`.

## Google Sans Flex

`assets/fonts/GoogleSansFlex.ttf`, the typeface of the Material look. SIL
Open Font License 1.1; full text in `assets/licenses/GoogleSansFlex-OFL.txt`.

## Material Symbols

`assets/fonts/MaterialSymbolsRounded.ttf`, the icons of the Material look.
Copyright Google LLC. Apache License 2.0; full text in
`assets/licenses/MaterialSymbols-Apache-2.0.txt`.

## HyperIsland-ToolKit

How a notification asks for the island of Xiaomi's HyperOS
(`android/app/src/main/kotlin/com/nischalpandey/noctune/widget/Island.kt`)
follows the format documented by
[HyperIsland-ToolKit](https://github.com/D4vidDf/HyperIsland-ToolKit).
Copyright 2025 D4vidDf. Apache License 2.0; full text in
`assets/licenses/MaterialSymbols-Apache-2.0.txt`.

## Lyrics romanization data

`assets/romanization/pinyin.bin`, made from the Unicode Han Database and
phrase-pinyin-data; licences in `assets/licenses/romanization.txt`.

## Service logos

The marks of the services that scrobbling connects to; see
`assets/licenses/logos.txt`.

## FFmpeg

On Android, the FFmpeg decoder offered under Settings > Playback > Decoder is
[FFmpeg](https://ffmpeg.org) 6.0 (branch `release/6.0`, commit
`b37bf81a7a9782438e4fe06a249329e279694494`), used under the GNU Lesser
General Public License version 2.1. It is built without any GPL or nonfree
part, with only the AAC, MP3, FLAC, ALAC, Opus and Vorbis audio decoders,
and linked statically into `libffmpegJNI.so` together with media3's JNI
wrapper. `tool/build_ffmpeg_decoder.sh` downloads that source and rebuilds
the library, so it can be rebuilt with a modified FFmpeg and put back into
`packages/just_audio/android/src/main/jniLibs/`. Configuration (arm64-v8a;
the other ABIs differ only in architecture flags):

```
--target-os=android --enable-static --disable-shared --disable-doc
--disable-programs --disable-everything --disable-avdevice
--disable-avformat --disable-swscale --disable-postproc --disable-avfilter
--disable-symver --enable-swresample --extra-ldexeflags=-pie
--disable-v4l2-m2m --disable-vulkan --enable-decoder=aac
--enable-decoder=mp3 --enable-decoder=flac --enable-decoder=alac
--enable-decoder=opus --enable-decoder=vorbis --arch=aarch64 --cpu=armv8-a
```

The licence text is in `assets/licenses/FFmpeg-LGPL-2.1.txt`.

## AndroidX Media (media3)

The FFmpeg decoder's Java classes and JNI wrapper
(`packages/just_audio/android/src/main/java/androidx/media3/decoder/ffmpeg/`)
are from [AndroidX Media](https://github.com/androidx/media) 1.4.1,
`libraries/decoder_ffmpeg`, unchanged, under the Apache License 2.0
(`assets/licenses/AndroidX-Media-Apache-2.0.txt`).

## just_audio

`packages/just_audio` is a copy of [just_audio](https://pub.dev/packages/just_audio)
0.10.6 by Ryan Heise, under the MIT licence in `packages/just_audio/LICENSE`.
NocTune changes only how its Android player is built, to offer the decoder
and output sample rate choices.

## Mozilla Rhino

On Android, the JavaScript runtime used to execute user-installed Mornye /
SpotiFLAC extension packages (`.spotiflac-ext`, `.sflx`, `.mornye-ext`) is
[Mozilla Rhino](https://github.com/mozilla/rhino) 1.7.15, used under the
Mozilla Public License 2.0.

