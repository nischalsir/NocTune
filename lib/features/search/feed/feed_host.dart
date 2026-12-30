// From Mornye (lib/widgets/home_feed/feed_host.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// its own names and imports.

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'explore.dart';

import '../../../core/tr.dart';
import '../../../third_party/mornye/material/sleeve_button.dart';

/// Where a song of a home extension stands: not here yet, on its way, or in
/// the library.
@immutable
class FeedSong {
  const FeedSong({
    required this.action,
    required this.owned,
    required this.current,
    required this.playing,
    required this.press,
    required this.tap,
  });

  /// What its one button does.
  final SleeveAction action;
  final bool owned;

  /// The player is on it.
  final bool current;
  final bool playing;

  /// A press on that button; null while the song is on its way.
  final VoidCallback? press;

  /// A press on the song itself: it plays, or pauses.
  final VoidCallback tap;
}

/// What the pieces of the page ask of the screen that shows them.
abstract interface class FeedHost {
  /// [coverSide] is how large its cover was drawn, for the page it opens.
  void open(BuildContext context, ExploreItem item, {double? coverSide});

  void menu(BuildContext context, ExploreItem item, {Offset? position});

  /// The whole of [section] on a page of its own.
  void openAll(BuildContext context, ExploreSection section);

  /// The page behind [mood], in the [color] its tile has.
  void openMood(BuildContext context, ExploreItem mood, {Color? color});

  /// Plays all of [songs] from the first.
  void playAll(BuildContext context, WidgetRef ref, List<ExploreItem> songs);

  /// Follows [song], one of [among] that are looked up together.
  FeedSong watchSong(
    BuildContext context,
    WidgetRef ref,
    ExploreItem song,
    List<ExploreItem> among,
  );
}

/// What a press on the button of a song does, for people who hear it.
String feedActionLabel(BuildContext context, SleeveAction action) {
  return switch (action) {
    SleeveAction.get => tr('Download'),
    SleeveAction.waiting || SleeveAction.loading => tr('Downloading…'),
    SleeveAction.retry => tr('Retry'),
    SleeveAction.pause => tr('Pause'),
    SleeveAction.play => tr('Play'),
    SleeveAction.open => tr('Open'),
  };
}

/// Marks the cover of [item] in [section], so that it travels when the whole
/// section opens.
Object feedCoverTag(ExploreSection section, ExploreItem item) =>
    ('home-feed', section, item.type, item.id);
