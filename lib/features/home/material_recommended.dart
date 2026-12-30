// From Mornye (lib/screens/home_tab_recommended.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: the shelves under
// the day's songs are the rest of what its own suggestions already found, and
// the page keeps the ways to tune and to refresh them.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tr.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../extensions/extension_models.dart';
import '../search/feed/explore.dart';
import '../search/feed/explore_host.dart';
import '../search/feed/feed_page.dart';
import '../search/feed/feed_plan.dart';
import '../search/feed/feed_sections.dart';
import 'taste_artists_shelf.dart';

/// The page behind Recommended for you in the Material look: all of the day's
/// [songs] under a wall of their covers, then the other shelves of [feed].
class MaterialRecommendedPage extends ConsumerStatefulWidget {
  /// Keyed by [feed], so that new suggestions are a new page.
  MaterialRecommendedPage({
    required this.feed,
    required this.songs,
    required this.personal,
  }) : super(key: ObjectKey(feed));

  final ExtensionHomeFeed feed;
  final List<ExtensionTrackResult> songs;

  /// Whether there was something to pick by.
  final bool personal;

  @override
  ConsumerState<MaterialRecommendedPage> createState() =>
      _MaterialRecommendedPageState();
}

class _MaterialRecommendedPageState
    extends ConsumerState<MaterialRecommendedPage> {
  late final _host = ExploreHost(ref);
  late final _day = ExploreSection.songs(
    tr('Recommended for You'),
    widget.songs,
  );

  /// Each song only on the first shelf that has it.
  late final List<FeedBlock> _shelves = () {
    final shown = {for (final song in widget.songs) song.uniqueKey};
    return [
      for (final section in suggestedSections(widget.feed))
        if ([
              for (final item in section.items)
                if (!shown.contains(item.result.uniqueKey)) item.result,
            ]
            case final songs when songs.isNotEmpty)
          FeedBlock(ExploreSection.songs(section.title, songs), FeedForm.picks),
    ];
  }();

  @override
  Widget build(BuildContext context) {
    final loading = ref.watch(
      homeDiscoveryFeedProvider.select((feed) => feed.isLoading),
    );
    return FeedPage(
      title: _day.title,
      note: widget.personal
          ? tr('From what you play and like')
          : tr('Play or like some songs, and these follow your taste'),
      host: _host,
      section: _day,
      form: FeedForm.picks,
      below: [
        for (final shelf in _shelves)
          SliverToBoxAdapter(
            key: ValueKey(('recommended', shelf.section.title)),
            child: Padding(
              padding: const EdgeInsets.only(top: feedSectionGap),
              child: FeedSection(block: shelf, host: _host, edge: feedEdge),
            ),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              feedEdge,
              feedSectionGap,
              feedEdge,
              0,
            ),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () =>
                      unawaited(showTasteArtistPickerDialog(context, ref)),
                  icon: const LookIcon(Icons.tune_rounded, size: 20),
                  label: Text(tr('Tune taste & artists')),
                ),
                FilledButton.tonalIcon(
                  onPressed: loading
                      ? null
                      : ref.read(discoveryRefreshProvider.notifier).bump,
                  icon: const LookIcon(Icons.refresh_rounded, size: 20),
                  label: Text(tr('Refresh suggestions')),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
