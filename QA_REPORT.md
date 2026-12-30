# NocTune QA report

Versions: from 2.4.1 (`f83caf2`) to 2.6.0. Dates: 2026-12-29 to 2026-12-31.
Tried on: a Xiaomi 15T Pro (Android 17, HyperOS 4, 120 Hz), an Android
emulator, and the automated tests (about 1,210, all passing). 2.6.0 was tried on
the emulator only, with the screen size and sharpness of the phone.

## Found and fixed

| Issue | Location | Severity | Reproduction | Root cause | Fix | Verification |
|---|---|---|---|---|---|---|
| App used all its time redrawing when the accent followed a new cover | Whole app | Medium | Accent from cover on, change song | Every widget listened to each step of the colour change | The colour glides in one place (`theme_glide.dart`) | `theme_glide_test.dart`; measured on the phone |
| Volume shown in the player stopped following the phone's keys | Player | Medium | Close the app's window by Back, open it again | The volume stream belonged to the old window | The stream is made again with the window | On the emulator |
| App started in the background lacked some of its Android parts | Background start | High | Start by a media button or widget without a window | Channels were added only by the window | `EngineChannels.kt` adds them to every engine | Live on the emulator |
| Home was drawn behind Settings all the time | Settings | Medium | Open Settings, watch the frame times | The page below did not know it was covered | Decoration stands still when not in front (`page_in_front.dart`) | Measured on the phone |
| 120 Hz was asked for once only | Whole app | Medium | Leave the app and come back | HyperOS forgets the wish | It is asked for again each time | Measured on the phone: cold start 518 to 613 ms, no late frame while scrolling Home |
| A search in Settings for "Performance mode" led nowhere | Settings, Search | Low | Search for it, tap it | The entry had no page | It opens Appearance | `settings_screen_test.dart` |
| Songs from the internet were missing from the listening history | Statistics | Medium | Play an online song, open Statistics | Only library songs were recorded | Both are recorded | `online_plays_test.dart` |
| Two downloads with one name overwrote each other, a broken one left half a file | Downloads | High | Download two songs with the same name | The name was not checked, the file written in place | Free names; a file is moved in when whole | Tests in `test/extensions` |
| The log could show keys of services | Logs | Medium | Export the log after a failed request | Messages were kept as they came | `log_redaction.dart` takes secrets out | `app_log_test.dart` |
| In Arabic the bar marked the wrong tab and buttons lay over titles | Whole app | Medium | Choose Arabic | Places counted from the left | Places counted from the start of the line | Tests and pictures of the pages |
| Appearance and sliders ran over their edge with large text | Settings | Low | Set Android's text to the largest | Rows of a fixed height | Rows grow with the text | Pictures of the pages at 2x text |
| The "What's new" window opened over the opening animation | Startup | Low | Open the app after an update | It did not wait | It waits for the opening | Seen in the running app |
| Profile picture was an oval in Settings | Settings | Low | Set a picture that is not square | It was stretched to its box | It is cut to a circle | Seen on the phone |
| Text on dark pages was pale and hard to read on Android 17 | Material look | High | Material look on Android 17 | Android turned its container colours round | The colours are worked out in the app from the wallpaper's own | Seen on the phone |
| Closing the keyboard in Search as covers dropped 13 to 16 frames | Search | Medium | Search, close the keyboard | Every cover was built anew for each height | Only a change of width builds them | Measured on the phone: 1 to 3 |
| Opening lyrics of a song without any emptied the page | Player, both looks | Medium | Play a song without lyrics, open Lyrics, wait 5 s | The controls hid as if there was something to read | They stay while there are no lyrics, and hide again with the next song that has some | `now_playing_test.dart` (fails without the fix), seen on the phone |
| An artist's share of the listening was too low (7% for 6.1 of 68 hours) | Profile | Low | Songs by several artists in the history, open Profile | Such a song counted once for each artist in the total | The share is of the real listening time | `profile_page_test.dart` (fails without the fix), seen on the phone |
| The play button of Search's large picture stood still while its song played | Search, Material | Low | Play the song of the large picture | The picture never told the button that its song plays | It does, and the button turns as on Home | `material_search_test.dart` (fails without the fix), seen on the phone |
| Accounts showed a Last.fm mark in a build that cannot sign in to it | Settings | Low | Open Settings, look at Accounts | The picture always drew three services | Only the services of the build are drawn | Seen on the phone |
| Audio info called the codec of a FLAC file "audio/raw" | Audio info | Low | Play a FLAC file, open Audio info | It named what the reader hands on | The line is left out; Format says FLAC | Seen on the phone |
| The player and downloads widgets ran over their edges | Widgets | Medium | Add a widget on a screen of 520 dpi | The picture was drawn at no more than 420 dpi, and HyperOS showed it at that size | The layout gives the picture its size | 2.6.0: on the emulator at 520 dpi in three sizes, not yet on HyperOS |
| "Save and add widget" did nothing on HyperOS | Widgets | Medium | Add a widget while "Home screen shortcuts" is not allowed | The phone refuses without telling the app | The sheet sees that nothing came, names the permission and opens its page | 2.6.0: on the emulator, not yet on HyperOS |
| Recommended for You offered songs for download that are on the phone | Home | Low | Have a song it recommends from another source | Only downloads made from the same source were known | A song with the same title and artist counts too, as it already did for playing | 2.6.0: `recommended_page_test.dart` |

### In more detail

- **Songs another app saved could not be moved** — Settings › Files. Severity: medium (nothing was lost, but "5 failed" gave no reason). Root cause: Android lets an app rename or remove only its own files. Fix in 2.6.0: Android asks once for all such songs; each is then copied, checked and removed, and a refusal is explained. Their lyrics files can't be removed, so the song gets a copy. Verification: on the emulator with three songs saved by another program, refused once (all as before) and allowed once (3 of 3 moved, the same byte for byte); `download_reorganizer_test.dart`.
- **A song could be lost when only the capitals of its name changed** and the phone refused to rename it. Severity: high, found by a test, never seen in use. Root cause: `moveSongFile` then copied the file onto itself and removed the copy. Fix in 2.6.0: it stops there. Verification: `download_reorganizer_test.dart` "are not emptied by a new name in other capitals" (fails without the fix).

- **Backup lost switches on restore** — Settings › Backup & Restore. Severity: high (silent data loss). Reproduction: turn off "Auto-update extensions", back up, restore on another phone: it is on again. Root cause: `BackupService._put` only accepts non-text settings listed in `_kinds`; eight newer switches were never added. Fix: all listed. Verification: `backup_test.dart` "no switch or slider is lost in a backup" works out each key's type from how the app reads it, so a future omission fails; live restore on the emulator.
- **App closed itself when the screen came on with lyrics open** — Now Playing › Lyrics (also the moving background). Severity: high (native crash, SIGSEGV in the drawing thread). Reproduction: lyrics open, music playing, lock and unlock; crashed twice within 11 rounds on the emulator. Root cause: blurred lines are kept as pictures (`toImageSync`); Flutter's OpenGL path crashes when that happens before the window has its surface back, and the app is told it is resumed a little earlier than that. Phones drawing with Vulkan take another path. Fix: `drawsOnScreen` follows Android's own "frames reach the screen" signal; pictures wait for it. Verification: 60 lock/unlock rounds without a crash; `now_playing_test.dart` checks no picture is kept without a screen.
- **Lock screen and notification kept a song's old lyrics** after its lyrics file was imported or removed. Severity: medium. Root cause: the player and the library write a song's address differently (`file:///…` and `/…`), so the same lyrics were kept twice and only one copy was refreshed (they were also looked up online twice). Fix: one key per library song (`lyricsKeyOf`). Verification: `shown_lyrics_test.dart`; import and removal while playing on the emulator.
- **Reading a FLAC file never ended** — song analysis, hi-res check, loudness (volume levelling, ReplayGain) and conversion. Severity: critical (one processor core busy for as long as the app ran, a converted file that grew without limit, everything queued behind it waiting). Reproduction: convert or measure any FLAC on the emulator; five of five runs were still going after 60 s, the 40 s song's output at 288 MB. Root cause: at the end of a FLAC file media3's `MediaExtractorCompat` hands out the last frame again and again instead of saying the file is over, and `FfmpegPcmReader` waited for that. Fix: a FLAC frame with the time of the one before ends the reading. Verification: on the emulator, 40 s of 96 kHz/24-bit: loudness 0.4 s, conversion 2 s, exactly 40.000 s long; WAV, ALAC, AAC, Ogg and Opus files also end.
- **FLAC files with short frame headers were read as silence** by the FFmpeg engine, those NocTune converts among them. Severity: high. Root cause: such frames leave the sample rate and depth to the start of the file, which `FfmpegAudioDecoder` never passed on, so each frame was refused and skipped without an error. Fix: the decoder gets the file's header, and `FlacEncoder` writes both values into every frame. Verification: converted files measure -18.82 LUFS like their source (before: "could not be read whole").
- **Deleting several songs asked once per song**, also for songs NocTune downloaded itself. Severity: medium. Fix: one question for all (`DeleteAudioChannel`), none for NocTune's own downloads beyond the app's. Verification: four downloads deleted on the emulator with one tap; `delete_track_test.dart`. The single question for songs of other apps was tried on the phone with ten songs.
- **A deleted download stayed marked as downloaded** until the next start, so it could not be downloaded again. Severity: medium. Fix: `forgetDownload` when the file is deleted. Verification: `download_history_test.dart`.
- **Downloads had no track total** ("3" instead of "3/5"), and log lines read "Instance of 'AudioAnalysisException'". Fixed; `tag_editor_test.dart`, and seen in real files.
- **"Shuffle" on an album or playlist did nothing until the music was paused**, and playing one in order turned shuffle off at the first pause. Severity: high. Reproduction: open an album, tap Shuffle: it plays in order. Root cause: Android's player answers `play` only when the music pauses or ends, and `playTracks` waited for that before the shuffle setting was made. Fix: starting songs no longer waits for the music to end. Verification: `noc_audio_handler_test.dart` "starting songs does not wait for the music to end", with a stand-in player that answers as Android does (failed before the fix).

## The walk on the phone (30 December 2026)

Version 2.5.0, Android 17 with HyperOS 4, a library of 436 songs.

- Material: Home, Library (songs, albums, artists, playlists, favourites, pull
  to scan), Repo, Search with results from the library and the internet, album,
  artist and playlist pages, the player, queue, synced and plain lyrics, audio
  info, profile, statistics, Rewind, and every page of Settings.
- Glass: Home, Library, Search, the player, Settings and Appearance. Changing
  between the looks works at once, without a restart.
- Update inside the app: found, downloaded, checked, and handed to Android's
  installer; its progress is in the notification and in the HyperIsland.
- Background: playing goes on after leaving the app; next and pause from the
  media keys work.
- Starting again after the app was ended: 0.44 s cold start, look, settings,
  song and place in it kept.
- Stress: per look, 12 rounds of quick changes between all tabs with fast
  scrolling and opening and closing the player. Memory rose to 645 MB (Glass)
  and 657 MB (Material) in the first six rounds and was no higher after the
  next six. No error in the app's log and no restart.

## The second walk on the phone (31 December 2026)

Version 2.5.0 with its data cleared, at its owner's wish.

- First run in Material, with the scan of 435 songs in under 30 seconds and no
  error; pull to scan.
- Restoring a backup: name, picture, 68 hours of listening, 239 songs, 122
  artists, 14 extensions and the settings came back.
- Converting five FLAC files to AAC; reorganising five of NocTune's own files.
- Deleting ten songs at once: one question by NocTune, one by Android.

## Not tested, or open

- The long stress run was not finished: the emulator's graphics stopped
  answering after about 120 rounds of locking and unlocking. The trace shows
  the emulator's OpenGL bridge; only two engines were alive.
- Opening an album page still has up to 19 late frames at 120 Hz, opening the
  player about 15.
- 2.6.0 was not run on a phone before it was published: its widgets, the
  move of other apps' songs and the snowfall are still to be seen there.
- On the phone, not tried by hand: Bluetooth timing, translation by AI, and
  signing in to ListenBrainz or Libre.fm.
- An update from inside the app was not installed to its end: the test offered
  an older version, which Android refuses. The universal APK was checked but
  not installed.
- A song after losing and regaining the connection may take long to start.
- Copied Kotlin code holds YouTube's public web keys, and plain HTTP is
  allowed for sources that need it; both unchanged.
- The iOS build was not tried.
