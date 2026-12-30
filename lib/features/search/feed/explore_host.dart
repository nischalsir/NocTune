// From Mornye (lib/screens/home_tab_feed.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: its own pages,
// player and downloads.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/tr.dart';
import '../../../third_party/mornye/material/sleeve_button.dart';
import '../../../third_party/mornye/material/steady_page_route.dart';
import '../../extensions/extension_controller.dart';
import '../../extensions/extension_models.dart';
import '../../home/taste_artists_shelf.dart'
    show downloadSuggestedTrack, playOnlineExtensionTrack;
import '../online_results.dart';
import 'explore.dart';
import 'feed_host.dart';
import 'feed_moods.dart' show feedMoodColor;
import 'feed_page.dart';

/// The songs of [items], to play one after the other.
List<ExtensionTrackResult> _songsOf(List<ExploreItem> items) => [
  for (final item in items)
    if (item.type == 'track') item.result,
];

/// Opens and plays what is on the page of an online source.
class ExploreHost implements FeedHost {
  const ExploreHost(this.ref);

  /// Of the page that shows the pieces.
  final WidgetRef ref;

  @override
  void open(BuildContext context, ExploreItem item, {double? coverSide}) =>
      switch (item.type) {
        'category' => openMood(context, item),
        'track' => playOnlineExtensionTrack(context, ref, item.result),
        _ => openOnlineCollection(context, item.result),
      };

  @override
  void menu(BuildContext context, ExploreItem item, {Offset? position}) =>
      item.type == 'track'
      ? unawaited(showOnlineSongMenu(context, ref, item.result))
      : open(context, item);

  @override
  void openAll(BuildContext context, ExploreSection section) {
    final more = section.more;
    _push(
      context,
      FeedPage(
        title: section.title,
        host: this,
        section: section,
        page: more == null
            ? null
            : (
                extensionId: section.items.first.result.providerId,
                section: more,
              ),
      ),
    );
  }

  @override
  void openMood(BuildContext context, ExploreItem mood, {Color? color}) =>
      _push(
        context,
        FeedPage(
          title: mood.name,
          host: this,
          mood: color ?? feedMoodColor(mood, 0),
          page: (extensionId: mood.result.providerId, section: mood.id),
        ),
      );

  void _push(BuildContext context, Widget page) => unawaited(
    Navigator.of(context).push(SteadyPageRoute<void>(builder: (_) => page)),
  );

  @override
  void playAll(BuildContext context, WidgetRef ref, List<ExploreItem> songs) {
    final queue = _songsOf(songs);
    if (queue.isEmpty) return;
    playOnlineExtensionTrack(context, ref, queue.first, queue: queue);
  }

  @override
  FeedSong watchSong(
    BuildContext context,
    WidgetRef ref,
    ExploreItem song,
    List<ExploreItem> among,
  ) {
    final result = song.result;
    final (busy, owned) = ref.watch(
      extensionControllerProvider.select(
        (state) => (
          state.downloadingKeys.contains(result.uniqueKey),
          state.downloadedPaths.containsKey(result.uniqueKey),
        ),
      ),
    );
    final current = ref.watch(
      currentMediaItemProvider.select(
        (item) =>
            item.value != null &&
            item.value!.title == result.title &&
            item.value!.artist == result.artist,
      ),
    );
    final playing =
        current &&
        ref.watch(
          playbackStateProvider.select((s) => s.value?.playing ?? false),
        );
    void tap() {
      if (current) {
        final handler = ref.read(audioHandlerProvider);
        unawaited(playing ? handler.pause() : handler.play());
      } else {
        playOnlineExtensionTrack(context, ref, result, queue: _songsOf(among));
      }
    }

    return FeedSong(
      action: busy
          ? SleeveAction.waiting
          : !owned
          ? SleeveAction.get
          : playing
          ? SleeveAction.pause
          : SleeveAction.play,
      owned: owned,
      current: current,
      playing: playing,
      tap: tap,
      press: busy
          ? null
          : owned
          ? tap
          : () => downloadSuggestedTrack(context, ref, result),
    );
  }
}

/// The app's own suggestions as sections of the same page, each song only in
/// the first that has it.
List<ExploreSection> suggestedSections(ExtensionHomeFeed? feed) {
  if (feed == null) return const [];
  final artist = feed.becauseArtist;
  final seen = <String>{};
  return [
    for (final (title, tracks) in [
      (tr('Quick picks'), feed.forYou),
      (
        artist.isEmpty
            ? tr('More like this')
            : tr('Because you listen to {artist}', {'artist': artist}),
        feed.becauseYouListenTo,
      ),
      (tr('Trending now'), feed.trending),
      (tr('Fresh finds'), feed.freshFinds),
    ])
      if ([
            for (final track in tracks)
              if (track.isTrack && seen.add(track.uniqueKey)) track,
          ]
          case final songs when songs.isNotEmpty)
        ExploreSection.songs(title, songs),
  ];
}
