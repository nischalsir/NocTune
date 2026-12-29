# Mornye glass look, step 1: theme and Home

Date: 2026-12-28. Status: approved by the owner on 2026-12-28 ("exactly ui like mornye").

## Goal

NocTune should look and feel like Mornye's glass style, page by page, on top
of NocTune's own backend, with Mornye's Home suggestions. This spec covers the
shared theme and Home. Later steps, each with its own spec: Library and the
collection pages, Search, Now Playing and lyrics, Settings. Each page is
checked by the owner on the phone before the next one starts.

## Decided by the owner

- The look is Mornye's **glass** style, not its Material style.
- Mornye's code is **copied with a notice** (LGPL-3.0-only, zarzet).
- NocTune's Home hero, stats card and Played/Plays list are **removed**.

## Approaches considered

1. **Copy selected pieces (chosen).** Copy the self-contained parts: mix
   builder, ranking, Top Picks cards, banner shader. Write the page around
   them against NocTune's providers. Exact look where it shows most.
2. **Copy Mornye's Home files whole.** About 20,000 lines tied to its
   download queue, settings, desktop, TV and translations. Its backend would
   have to come too, which goes against "copy my backend".
3. **Rebuild from scratch.** No Mornye notice for the new parts, but slower
   and less exact. The owner chose copying.

## Home, top to bottom

1. **Title**: large "Home" that scrolls away with the page. A round
   search button opens the search NocTune's Home has now, with results on
   Home itself. A round shuffle button beside it plays the whole library
   shuffled; the Library page has no such button, so it would otherwise be
   lost. Mornye has a profile button there, which NocTune has no use for.
2. **Top Picks for You**: tall 3:4 cards, one and part of the next on screen.
   The day's mixes alternate with up to three library albums. Mixes are
   colour banners whose folds slowly move; radio mixes show artist circles;
   albums show their cover melting into its own blur. Mornye's logo on the
   cards becomes the NocTune name.
3. **Recently Played**: albums, latest first.
4. **Continue listening**: cover, title, artist, progress and a round play
   button, for the restored or current song. Only while there is no Recently
   Played, as in Mornye.
5. **Quick play**: nine covers, 3 x 3. Most played of the last four weeks,
   then daily picks. A tap plays that song and the others after it.
6. **Recently added**.
7. **Recommended**: the existing online section with its current shelves and
   buttons, restyled only.

A section with nothing to show is left out. Titles with a chevron open the
full list. An empty library keeps the current welcome and scan buttons, and
the scan banner stays. Tapping a mix opens NocTune's collection page with
Play, Shuffle and the songs; its restyling belongs to the Library step.

## Suggestions

Mornye's rules, unchanged: at least 30 songs, at most 12 mixes of about 40
songs (20 at least), no artist above a fifth of a mix. Kinds: Favorites,
genre, artist, decade, year, New Additions, Rediscover, Discover, Deep Cuts
and artist radio. Built once a day off the main thread, kept until the day
ends or the library changes by a tenth.

Inputs come from the existing `tracks` and `plays` tables: genre, artist,
album, year, date added, favourites and play times. No database change; only
new read queries. "Mixed for you" (`taste_mix.dart`) is replaced by these.

Mornye also feeds a learned listening model into the mixes. NocTune has no
such model; the builder treats it as optional, so it is left out.

## Theme

- Dark: black page, `#1C1C1E` cards, `#98989F` secondary text. Light:
  white page, `#F2F2F7` cards, `#6C6C70` secondary text.
- Typeface: Inter, as in the glass style. Now Playing and lyrics keep theirs
  until their step, so their word-fill layout is not disturbed.
- Colours apply to every page at once, so pages do not clash half way.
  Layouts change page by page.
- Kept: accent from the cover art, the bottom bar, its order and its fold,
  the mini-player, light and dark mode.

## Not in this step

- Mornye's Edit Home, pins, radio stations, podcasts, new releases and
  extension playlists in Top Picks.
- Any change to how online songs are found, streamed or downloaded.
- Any push or release.

## Also removed with the old Home

The listening-time pill, and the Albums and Favourites shelves, which
Mornye's Home does not have. Albums and Favourites stay in the
Library. Play counts and listening time are still recorded.

## Code and licence

- Copied files go in `lib/third_party/mornye/`, each with a header naming the
  source, copyright, LGPL-3.0-only and that it was changed.
- `LICENSE` (LGPL) and `COPYING` (GPL) go beside them, into the in-app
  licences page and into `THIRD_PARTY_NOTICES.md`. README only describes the new Home.
- Those files must stay open source, so NocTune's source stays public.
- Mornye's logo and name are not used as branding.
- Work happens on the branch `feat/mornye-ui`.

## Checks

- Unit tests: which mixes appear, sizes, artist share, same mixes all day,
  none below 30 songs; Quick play order; Recently Played order.
- Widget tests: Home with a full, small and empty library, light and dark,
  large text; existing shell tests updated for the new Home.
- `flutter analyze` clean and all tests passing.
- Banner motion stops off screen, with reduced motion, and with Lighter
  effects on.
- Installed on the owner's phone for approval before the Library step.
