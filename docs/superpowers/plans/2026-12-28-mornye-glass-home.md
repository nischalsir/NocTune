# Mornye glass Home: implementation plan

**Goal:** NocTune's Home looks and behaves like Mornye's glass Home, with Mornye's daily library mixes, on NocTune's own backend.

**Spec:** `docs/superpowers/specs/2026-12-28-mornye-glass-home-design.md` (approved 2026-12-28). Run inline in one session.

**Approach:** Mornye's self-contained parts (mix builder, ranking, Top Picks cards, silk shader) are copied into `lib/third_party/mornye/` and trimmed of its services. The page, its data and its shelves are written against NocTune's providers with Mornye's measurements.

## Rules for every task

- Nothing committed, pushed or released without the owner asking.
- Copied files: LGPL-3.0-only header (source, copyright, "changed for NocTune").
- `dart format` on own files by explicit path only.
- No database schema change. Online finding, streaming and downloading code untouched; only its shelf's look changes.
- Test runs have a time limit.

## Tasks

1. **Mix builder.** `lib/third_party/mornye/{playable_media,artist_names,autoplay_signal,autoplay_rank,library_mixes}.dart`; `test/home/library_mixes_test.dart`.
   Verify: none under 30 songs; 20 to 40 songs per mix; no artist over a fifth of a mix that isn't theirs; same day gives the same mixes; JSON round trip.
2. **Data.** Repository `playsBetween(start, end)` and `recentlyPlayedAlbums()`; `lib/features/home/home_mixes.dart` (`libraryMixesProvider`, `libraryMixesStale`, titles) and `home_picks.dart` (`quickPicks`, album picks, `takeByTurns`).
   Verify: repository and pick tests; stale rules (new day, a tenth and at least 10 songs, empty).
3. **Theme.** `noc_palette.dart`, `noc_theme.dart`, `noc_backdrop.dart`: Mornye's colours, Inter, its text sizes. Player and lyrics keep Google Sans Flex.
   Verify: theme test for the pinned values; existing suite.
4. **Top Picks cards.** Mix, station and album cards plus shader, drift clock and visibility listener.
   Verify: widget tests; drift stops off screen, with reduced motion and with Lighter effects.
5. **Home page.** `home_screen.dart`, `home_shelves.dart`, `top_picks.dart`; `MixScreen` in `collection_screen.dart`; online shelf restyled. Old hero, feed, rows and taste mix removed with their tests.
   Verify: full, small and empty library; light and dark; large text; search and back; shell tests.
6. **Notices.** `assets/licenses/Mornye-LGPL-3.0.txt`, in-app licences, `THIRD_PARTY_NOTICES.md`.
   Verify: the asset loads in a test.
7. **Whole check.** `flutter analyze` clean, full `flutter test`, rendered pictures of Home in both themes compared with Mornye's code.

## Review focus

- Songs with no artist, album, genre or cover: still placed, no blank titles, no crash.
- Songs deleted since the mixes were made: dropped; a mix left under 10 songs is hidden.
- Library growing during the first scan: mixes wait for the scan to end.
- Day changing while Home stays open: mixes are remade on return to the app.
- Very large text: headings and tiles do not overflow.
