// The page of an album, an artist, a playlist or a mix in the Material look,
// from Mornye (lib/screens/library_mix_screen.dart,
// lib/screens/library_tracks_folder_screen.dart,
// lib/widgets/collection_scaffold.dart, lib/widgets/album_detail_header.dart,
// lib/widgets/album_track_tile.dart, lib/widgets/disc_separator_chip.dart,
// lib/widgets/collection_find.dart, lib/widgets/collection_hero/
// collection_collage.dart and hero_artist_portrait.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's library, player
// and pages.

import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../../data/models/playlist.dart';
import '../../data/models/track.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/material/album_carousel.dart';
import '../../third_party/mornye/material/app_icon_button.dart';
import '../../third_party/mornye/material/app_search_field.dart';
import '../../third_party/mornye/material/bar_back_button.dart';
import '../../third_party/mornye/material/collection_hero.dart';
import '../../third_party/mornye/material/collection_tint.dart';
import '../../third_party/mornye/material/cover_collage.dart';
import '../../third_party/mornye/material/expressive_pressable.dart';
import '../../third_party/mornye/material/hero_buttons.dart';
import '../../third_party/mornye/material/hero_scope.dart'
    show collectionMarginOf;
import '../../third_party/mornye/material/late_part.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/material/material_layer.dart';
import '../../third_party/mornye/material/material_popups.dart';
import '../../third_party/mornye/material/rolling_count_text.dart';
import '../../third_party/mornye/material/separated_wrap.dart';
import '../../third_party/mornye/material/soft_cover.dart';
import '../../third_party/mornye/material/top_bar_frost.dart';
import '../../third_party/mornye/onboarding/onboarding_shapes.dart';
import '../../third_party/mornye/zoom_route.dart';
import 'artist_portraits.dart';
import 'collection_actions.dart';
import 'library_options.dart';
import 'material_library_cells.dart';

/// The frame of a collection's page: its large cover with the main action in
/// the corner, which a scroll folds into the bar, over the page's [slivers].
/// The whole page takes the colours of [tint].
class MaterialCollectionPage extends StatefulWidget {
  const MaterialCollectionPage({
    super.key,
    required this.title,
    required this.kind,
    required this.picture,
    required this.tint,
    this.portrait,
    this.subtitle,
    this.meta,
    this.actions,
    this.barActions,
    this.findHint,
    this.onFind,
    required this.slivers,
  });

  final String title;
  final HeroPictureKind kind;

  /// Builds the picture for its side at rest.
  final Widget Function(BuildContext context, double side) picture;

  /// The cover that gives the page its colours.
  final String? tint;
  final Widget? portrait;
  final Widget? subtitle;
  final Widget? meta;

  /// See [CollectionHero.actions].
  final Widget? actions;
  final List<Widget>? barActions;

  /// What the field of [MaterialCollectionPageState.search] says.
  final String? findHint;

  /// Told what is looked for, trimmed, and empty once that is over.
  final ValueChanged<String>? onFind;
  final List<Widget> slivers;

  @override
  State<MaterialCollectionPage> createState() => MaterialCollectionPageState();
}

class MaterialCollectionPageState extends State<MaterialCollectionPage> {
  final _scroll = ScrollController();
  final _words = TextEditingController();
  final _focus = FocusNode(debugLabel: 'collection-find');
  bool _finding = false;

  @override
  void dispose() {
    _scroll.dispose();
    _words.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Puts the search field in the place of the cover, or ends it.
  void search() {
    if (_finding) return _endSearch();
    setState(() => _finding = true);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _endSearch() {
    _focus.unfocus();
    _words.clear();
    setState(() => _finding = false);
    widget.onFind?.call('');
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_finding,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _endSearch();
    },
    child: CollectionTint(
      source: widget.tint,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // Under the tint, so that the head is in the page's own colours.
        body: Builder(
          builder: (context) => CustomScrollView(
            controller: _scroll,
            keyboardDismissBehavior: _finding
                ? ScrollViewKeyboardDismissBehavior.onDrag
                : ScrollViewKeyboardDismissBehavior.manual,
            slivers: [
              if (_finding)
                _FindBar(
                  controller: _words,
                  focusNode: _focus,
                  hint: widget.findHint!,
                  onChanged: (words) => widget.onFind?.call(words.trim()),
                  onClose: _endSearch,
                )
              else
                CollectionHero(
                  kind: widget.kind,
                  title: widget.title,
                  picture: widget.picture,
                  portrait: widget.portrait,
                  subtitle: widget.subtitle,
                  meta: widget.meta,
                  actions: widget.actions,
                  barActions: widget.barActions,
                ),
              if (collectionFormOf(context) == CollectionForm.side)
                for (final sliver in widget.slivers)
                  SliverPadding(
                    key: sliver.key,
                    padding: EdgeInsets.symmetric(
                      horizontal: collectionMarginOf(context) - _margin,
                    ),
                    sliver: sliver,
                  )
              else
                ...widget.slivers,
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 32 + MediaQuery.paddingOf(context).bottom,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The side margin the lists of a collection's page set themselves.
const _margin = 16.0;

/// The search field, pinned where the page's cover was: a button that ends
/// the search and the field, which takes the focus as it appears.
class _FindBar extends StatelessWidget {
  const _FindBar({
    required this.controller,
    required this.focusNode,
    required this.hint,
    required this.onChanged,
    required this.onClose,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => SliverAppBar(
    key: const ValueKey('collection-find-bar'),
    pinned: true,
    automaticallyImplyLeading: false,
    toolbarHeight: 64,
    // The page passes under the bar, which frosts it.
    backgroundColor: Colors.transparent,
    surfaceTintColor: Colors.transparent,
    scrolledUnderElevation: 0,
    flexibleSpace: const TopBarFrost(),
    leadingWidth: BarBackButton.slotWidth(context),
    leading: BarBackButton(onPressed: onClose),
    titleSpacing: 0,
    title: Padding(
      padding: EdgeInsetsDirectional.only(
        end: detailHeaderEdgeInset(context) + 8,
      ),
      child: AppSearchField(
        controller: controller,
        focusNode: focusNode,
        autofocus: true,
        hintText: hint,
        clearTooltip: tr('Clear'),
        onChanged: onChanged,
        onClear: () {
          onChanged('');
          focusNode.requestFocus();
        },
      ),
    ),
  );
}

// ---------------------------------------------------------------- The head

/// Play in the corner of the cover, which pauses and resumes while a song of
/// the collection is on, and Shuffle after [more] in the row beside the
/// details.
class CollectionPlayActions extends ConsumerWidget {
  const CollectionPlayActions({
    super.key,
    required this.isCurrent,
    required this.onPlay,
    required this.onShuffle,
    this.more = const [],
  });

  /// Watches whether the player is on a song of the collection.
  final bool Function(WidgetRef ref) isCurrent;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;

  /// More buttons for the row.
  final List<Widget> more;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (HeroScope.placeOf(context) == HeroPlace.row) {
      return HeroActionRow(
        children: [
          ...more,
          HeroRowButton(
            icon: Icons.shuffle,
            label: tr('Shuffle'),
            onPressed: onShuffle,
          ),
        ],
      );
    }
    final current = isCurrent(ref);
    final playing =
        current &&
        ref.watch(
          playbackStateProvider.select(
            (state) => state.value?.playing ?? false,
          ),
        );
    final handler = ref.read(audioHandlerProvider);
    return HeroMainButton(
      icon: playing ? Icons.pause : Icons.play_arrow,
      label: playing ? tr('Pause') : tr('Play'),
      playing: playing,
      onPressed: !current
          ? onPlay
          : playing
          ? handler.pause
          : handler.play,
    );
  }
}

/// What is in a collection, as plain words with a middle dot between them. A
/// count that changes rolls.
class CollectionMeta extends StatelessWidget {
  const CollectionMeta(this.items, {super.key, this.qualities = const {}});

  final List<String> items;

  /// How many songs an album has of each quality. The most common one ends
  /// the line, and with several a tap lists them.
  final Map<String, int> qualities;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final quality = qualities.isEmpty
        ? null
        : qualities.entries.reduce((a, b) => b.value > a.value ? b : a).key;
    return SeparatedWrap(
      separator: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text('·', style: style),
      ),
      items: [
        for (final item in items) RollingCountText(item, style: style),
        if (quality != null && qualities.length == 1)
          Text(quality, style: style)
        else if (quality != null)
          Semantics(
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => showMaterialSheet<void>(
                context,
                builder: (context) => _QualitiesSheet(qualities),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(child: Text(quality, style: style)),
                  LookIcon(Icons.expand_more, size: 16, color: style?.color),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _QualitiesSheet extends StatelessWidget {
  const _QualitiesSheet(this.qualities);

  final Map<String, int> qualities;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        const MaterialSheetHandle(),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
          child: Text(
            tr('Audio quality'),
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
        for (final MapEntry(:key, :value) in qualities.entries)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 24),
            title: Text(key),
            subtitle: Text(songCount(value)),
          ),
      ],
    ),
  );
}

/// How many of [tracks] have each quality, for [CollectionMeta].
Map<String, int> collectionQualities(List<Track> tracks, QualityLabel label) {
  final counts = <String, int>{};
  for (final track in tracks) {
    final quality = label.of(track);
    if (quality != null) counts[quality] = (counts[quality] ?? 0) + 1;
  }
  return counts;
}

/// The words under a collection's name, and who it is by. [onTap] opens
/// their page.
class CollectionCredit extends StatelessWidget {
  const CollectionCredit(this.text, {super.key, this.onTap});

  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final words = Text(text, maxLines: 2, overflow: TextOverflow.ellipsis);
    return onTap == null
        ? words
        : Semantics(
            button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: words,
            ),
          );
  }
}

/// The artist's portrait beside their name under a wide cover. It takes no
/// room while no picture of them is known.
class HeroArtistPortrait extends ConsumerWidget {
  const HeroArtistPortrait({
    super.key,
    required this.artist,
    required this.onTap,
  });

  static const size = 44.0;

  final String artist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final picture = ref.watch(artistPortraitProvider(artist)).value?.uri;
    return LatePart(
      child: picture == null
          ? null
          : Padding(
              padding: const EdgeInsetsDirectional.only(end: 12),
              child: GestureDetector(
                // The name beside it opens the same page and is read out.
                excludeFromSemantics: true,
                onTap: onTap,
                child: SizedBox.square(
                  dimension: size,
                  child: SoftCover(
                    radius: 0,
                    outline: SoftShape.cookie9,
                    shaped: true,
                    child: LibraryPicture(picture, icon: CupertinoIcons.person),
                  ),
                ),
              ),
            ),
    );
  }
}

// ------------------------------------------------------------- The collage

/// A song's album and its cover, for a collage.
typedef CollagePick = ({String album, String? cover});

CollagePick collagePickOf(Track track) => (
  album: (track.album ?? '').trim().isEmpty
      ? 'song ${track.id}'
      : '${(track.albumArtist ?? track.artist ?? '').trim().toLowerCase()}|'
            '${track.album!.trim().toLowerCase()}',
  cover: track.artPath,
);

/// The first song of each album in [songs], as many as a collage shows.
/// Songs with a cover come first.
List<CollagePick> collagePicks(Iterable<CollagePick> songs) {
  final covered = <String, CollagePick>{};
  final bare = <String, CollagePick>{};
  // The start of a long list says enough about it.
  for (final song in songs.take(400)) {
    if (covered.containsKey(song.album)) continue;
    if (song.cover?.isNotEmpty ?? false) {
      covered[song.album] = song;
      if (covered.length == CoverCollage.most) break;
    } else {
      bare.putIfAbsent(song.album, () => song);
    }
  }
  return [
    ...covered.values,
    for (final song in bare.values)
      if (!covered.containsKey(song.album)) song,
  ].take(CoverCollage.most).toList();
}

/// A collection's picture made of its songs' covers, led by that of [lead].
class CollectionCollage extends StatelessWidget {
  const CollectionCollage({
    super.key,
    required this.picks,
    required this.size,
    this.lead,
  });

  final List<CollagePick> picks;
  final double size;
  final CollagePick? lead;

  @override
  Widget build(BuildContext context) {
    final lead = this.lead;
    return CoverCollage(
      size: size,
      lead: lead?.album,
      covers: [
        for (final pick in [
          ...picks,
          if (lead != null && !picks.any((pick) => pick.album == lead.album))
            lead,
        ])
          CollageCover(pick.album, (_, _) => LibraryPicture(pick.cover)),
      ],
    );
  }
}

/// A picture whose songs came after its page fades in over the single cover
/// the page opened with, which [before] builds.
class CollageArrival extends StatelessWidget {
  const CollageArrival({super.key, this.before, required this.child});

  final WidgetBuilder? before;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final before = this.before;
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 150), Curves.easeOut),
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: before == null ? 1 : 0, end: 1),
      duration: motion.duration,
      curve: motion.curve,
      child: child,
      builder: (context, shown, child) => Stack(
        fit: StackFit.expand,
        children: [
          if (before != null && shown < 1)
            Opacity(
              key: const ValueKey('before'),
              opacity: 1 - shown * shown,
              child: before(context),
            ),
          Opacity(
            key: const ValueKey('after'),
            opacity: shown.clamp(0, 1),
            child: child,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------- Under the head

/// The heading of one section of a page, such as an artist's Albums or Songs.
/// With [onShowAll] a chevron follows it and opens the whole list.
class CollectionSectionTitle extends StatelessWidget {
  const CollectionSectionTitle(this.title, {super.key, this.onShowAll});

  final String title;
  final VoidCallback? onShowAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showAll = onShowAll;
    // Both kinds are a 48 dp row, so a chevron coming later moves nothing.
    Widget row = SizedBox(
      height: math.max(48, MediaQuery.textScalerOf(context).scale(28)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 2,
        children: [
          Flexible(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleLarge?.copyWith(
                color: theme.colorScheme.onSurface,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          if (showAll != null)
            LookIcon(
              Icons.chevron_right_rounded,
              size: 24,
              color: theme.colorScheme.onSurfaceVariant,
            ),
        ],
      ),
    );
    row = showAll == null
        ? Semantics(header: true, child: row)
        : Semantics(
            button: true,
            header: true,
            label: title,
            onTap: showAll,
            excludeSemantics: true,
            child: PhonePressGive(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: showAll,
                child: row,
              ),
            ),
          );
    return Padding(
      padding: const EdgeInsets.fromLTRB(_margin, 12, _margin, 0),
      child: Align(alignment: AlignmentDirectional.centerStart, child: row),
    );
  }
}

/// Quiet text over each disc of an album, in line with the content of the
/// run under it.
class DiscSeparator extends StatelessWidget {
  const DiscSeparator(this.disc, {super.key});

  final int disc;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(28, 20, 16, 4),
      child: Text(
        tr('Disc {disc}', {'disc': disc}),
        style: Theme.of(context).textTheme.titleSmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ),
  );
}

/// An artist's albums turned by hand above their songs.
class ArtistAlbumStrip extends ConsumerWidget {
  const ArtistAlbumStrip({
    super.key,
    required this.albums,
    required this.enabled,
  });

  final List<TrackGroupSummary> albums;

  /// False while the page selects songs.
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AlbumCarousel(
    enabled: enabled,
    albums: [
      for (final album in albums)
        CarouselAlbum(
          id: album.name,
          title: album.name,
          details: [
            ?album.year?.toString(),
            songCount(album.trackCount),
          ].join(' · '),
          cover: (_, _) =>
              LibraryPicture(album.artPath, icon: CupertinoIcons.square_stack),
          onOpen: () => openLibraryGroup(context, TrackGroup.album, album),
          onMenu: (_) => showGroupMenu(
            context,
            ref,
            group: TrackGroup.album,
            summary: album,
            title: album.name,
            onOpen: () => openLibraryGroup(context, TrackGroup.album, album),
          ),
        ),
    ],
  );
}

/// A cover of a shelf, and the page that grows out of it.
typedef CollectionShelfItem = ({
  String? cover,
  String title,
  String subtitle,
  WidgetBuilder page,
});

/// A row of covers under a collection's songs, each under its name.
class CollectionShelf extends StatelessWidget {
  const CollectionShelf({
    super.key,
    required this.title,
    required this.items,
    this.onShowAll,
  });

  final String title;
  final VoidCallback? onShowAll;
  final List<CollectionShelfItem> items;

  static const _cover = 148.0;
  static const radius = 16.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurface,
      fontWeight: FontWeight.w600,
    );
    final line = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final scaler = MediaQuery.textScalerOf(context);
    double height(TextStyle? style) =>
        scaler.scale(style?.fontSize ?? 14) * (style?.height ?? 1.35);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: CollectionSectionTitle(title, onShowAll: onShowAll),
        ),
        SizedBox(
          height: _cover + 8 + 2 * height(name) + 2 + height(line) + 4,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: _margin),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final item = items[index];
              return Semantics(
                button: true,
                label: item.subtitle.isEmpty
                    ? item.title
                    : '${item.title}, ${item.subtitle}',
                excludeSemantics: true,
                child: ExpressivePressable.builder(
                  tapBounce: false,
                  builder: (context, pressed) => InkWell(
                    onTap: () => pushFromCard<void>(
                      context,
                      cardRadius: radius,
                      builder: item.page,
                    ),
                    onHighlightChanged: pressed,
                    borderRadius: BorderRadius.circular(radius),
                    child: SizedBox(
                      width: _cover,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(radius),
                            child: SizedBox.square(
                              dimension: _cover,
                              child: LibraryPicture(
                                item.cover,
                                icon: CupertinoIcons.square_stack,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Flexible(
                            child: Text(
                              item.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: name,
                            ),
                          ),
                          if (item.subtitle.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              item.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: line,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// The buttons at the end of the page's bar. The page's main button docks
/// where the first ones were.
class CollectionBar extends StatelessWidget {
  const CollectionBar({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 8,
    children: [
      for (final (index, child) in children.indexed)
        index == children.length - 1
            ? child
            : HeroScope.givesWay(context, child),
    ],
  );
}

/// A button of the page's bar.
class CollectionBarButton extends StatelessWidget {
  const CollectionBarButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;

  /// Given the button's own context, for a menu to open from.
  final ValueChanged<BuildContext> onPressed;

  @override
  Widget build(BuildContext context) => Builder(
    builder: (button) => AppIconButton(
      tooltip: label,
      icon: LookIcon(icon),
      onPressed: () => onPressed(button),
    ),
  );
}
