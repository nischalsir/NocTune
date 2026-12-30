// From Mornye (lib/providers/explore_provider.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: an entry is one of
// its own online results, the answer is kept in its own settings, and a page
// can also be made of the app's own suggestions.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/app_log.dart';
import '../../../core/kept_options.dart';
import '../../extensions/extension_controller.dart';
import '../../extensions/extension_models.dart';

/// The space beside what is on the page.
const feedEdge = 16.0;

/// The extension whose front page fills Search; empty for the first that has
/// one.
const searchFeedSource = KeptOption('search_feed_source', '');

/// An entry of an extension's front page.
@immutable
class ExploreItem {
  const ExploreItem(this.result, {this.map = const {}});

  factory ExploreItem.fromMap(Map<String, Object?> map) =>
      ExploreItem(ExtensionTrackResult.fromMap(map), map: map);

  final ExtensionTrackResult result;

  /// What the extension says of it beyond [result].
  final Map<String, Object?> map;

  String? _text(String key) => switch (map[key]) {
    final String text when text.trim().isNotEmpty => text.trim(),
    _ => null,
  };

  String get id => result.id;
  String get uri => _text('uri') ?? '';

  /// A mood is a category; everything else is what [result] is.
  String get type => switch (_text('type')?.toLowerCase()) {
    'category' => 'category',
    'station' => 'station',
    _ => result.itemType,
  };
  String get name => result.title;
  String get artists => result.artist;
  String? get description => _text('description');
  String? get coverUrl => result.coverUrl;
  String? get featuredCoverUrl => _text('featured_cover_url');
  String? get heading => _text('heading');
  bool get explicit => const {'true', '1'}.contains(_text('explicit'));

  /// The main colour of the picture as the extension gives it, opaque ARGB.
  int? get color => switch (_text('color')) {
    final text? when _hexColor.hasMatch(text) =>
      0xff000000 | int.parse(text.substring(1), radix: 16),
    _ => null,
  };

  static final _hexColor = RegExp(r'^#[0-9a-fA-F]{6}$');
}

/// A titled part of a front page.
@immutable
class ExploreSection {
  const ExploreSection({
    required this.uri,
    required this.title,
    required this.items,
    this.isQuickPicks = false,
    this.isFeatured = false,
    this.isMoods = false,
    this.isRanked = false,
    this.more,
    this.total,
  });

  factory ExploreSection.fromMap(Map<String, Object?> map) {
    final items = [
      for (final item in map['items'] as List<Object?>? ?? const [])
        if (item is Map<Object?, Object?> &&
            // NocTune plays music only.
            !const {'show', 'podcast', 'episode'}.contains(item['item_type']))
          ExploreItem.fromMap(item.cast<String, Object?>()),
    ];
    final layout = map['layout'];
    final more = map['more']?.toString().trim() ?? '';
    final total = map['total'];
    return ExploreSection(
      uri: map['uri'] as String? ?? '',
      title: map['title'] as String? ?? '',
      items: items,
      // Older front pages name no layout, and only songs have rows.
      isQuickPicks:
          (layout == null || layout == 'quick-picks') &&
          items.isNotEmpty &&
          items.every((item) => item.type == 'track'),
      isFeatured: layout == 'featured',
      isMoods: layout == 'moods',
      isRanked: map['ranked'] == true,
      more: more.isEmpty ? null : more,
      total: total is num && total > 0 ? total.toInt() : null,
    );
  }

  /// A shelf of the app's own suggestions.
  ExploreSection.songs(this.title, List<ExtensionTrackResult> songs)
    : uri = title,
      items = [for (final song in songs) ExploreItem(song)],
      isQuickPicks = true,
      isFeatured = false,
      isMoods = false,
      isRanked = false,
      more = null,
      total = null;

  final String uri;
  final String title;
  final List<ExploreItem> items;
  final bool isQuickPicks;
  final bool isFeatured;

  /// Tiles of moods and genres; each opens a page of its own.
  final bool isMoods;

  /// The order of [items] is a chart.
  final bool isRanked;

  /// What the extension takes back to send the whole list, if there is one.
  final String? more;

  /// How many entries the whole list has, if the service says so.
  final int? total;
}

List<ExploreSection> _sectionsOf(List<Object?> raw) => [
  for (final section in raw)
    if (section is Map<Object?, Object?>)
      if (ExploreSection.fromMap(section.cast<String, Object?>())
          case final section when section.items.isNotEmpty)
        section,
];

/// The extensions with a front page of their own.
final feedSourcesProvider = Provider<List<InstalledExtension>>((ref) {
  final extensions = ref.watch(
    extensionControllerProvider.select((state) => state.extensions),
  );
  return [
    for (final extension in extensions)
      if (extension.enabled && extension.hasHomeFeed) extension,
  ];
});

/// The extension whose front page fills Search; null when none has one.
final feedSourceProvider = Provider<InstalledExtension?>((ref) {
  final sources = ref.watch(feedSourcesProvider);
  final chosen = ref.watch(
    keptOptionsProvider.select((options) => options.of(searchFeedSource)),
  );
  return sources.where((source) => source.id == chosen).firstOrNull ??
      sources.firstOrNull;
});

@immutable
class ExploreState {
  const ExploreState({
    this.isLoading = false,
    this.failed = false,
    this.sections = const [],
    this.fetched,
  });

  final bool isLoading;
  final bool failed;
  final List<ExploreSection> sections;
  final DateTime? fetched;
}

/// The front page of the chosen extension. The last answer shows at once, and
/// stays while a new one is on its way or can't be had.
class ExploreNotifier extends Notifier<ExploreState> {
  static const _key = 'search_feed';
  static const _fresh = Duration(minutes: 5);

  int _request = 0;
  Future<void>? _running;

  String? get _source => ref.read(feedSourceProvider)?.id;

  @override
  ExploreState build() {
    ref.listen(feedSourceProvider.select((source) => source?.id), (_, _) {
      _request++;
      _running = null;
      state = _kept();
    });
    return _kept();
  }

  ExploreState _kept() {
    final source = _source;
    final raw = ref.read(sharedPreferencesProvider).getString(_key);
    if (source == null || raw == null) return const ExploreState();
    try {
      if (jsonDecode(raw)
          case {
            'source': final String from,
            'at': final int at,
            'sections': final List<Object?> sections,
          }
          when from == source) {
        return ExploreState(
          sections: _sectionsOf(sections),
          fetched: DateTime.fromMillisecondsSinceEpoch(at),
        );
      }
    } on FormatException {
      // Read again.
    }
    return const ExploreState();
  }

  /// Reads the front page unless the one here is fresh, or in any case with
  /// [again].
  Future<void> fetch({bool again = false}) {
    final fetched = state.fetched;
    if (!again &&
        state.sections.isNotEmpty &&
        fetched != null &&
        DateTime.now().difference(fetched) < _fresh) {
      return Future.value();
    }
    final running = _running;
    if (running != null) return running;
    final fetching = _running = _fetch();
    return fetching.whenComplete(() {
      if (identical(_running, fetching)) _running = null;
    });
  }

  Future<void> _fetch() async {
    final source = _source;
    if (source == null) return;
    final request = ++_request;
    final before = state;
    // Set once the page that asks has been built.
    await Future<void>.value();
    if (!ref.mounted || request != _request) return;
    state = ExploreState(
      isLoading: true,
      sections: before.sections,
      fetched: before.fetched,
    );
    try {
      final raw = await ref.read(extensionChannelProvider).exploreFeed(source);
      if (!ref.mounted || request != _request) return;
      final sections = _sectionsOf(raw);
      final now = DateTime.now();
      state = ExploreState(
        sections: sections.isEmpty ? before.sections : sections,
        fetched: now,
      );
      if (sections.isEmpty) return;
      await ref
          .read(sharedPreferencesProvider)
          .setString(
            _key,
            jsonEncode({
              'source': source,
              'at': now.millisecondsSinceEpoch,
              'sections': raw,
            }),
          );
    } on Exception catch (error) {
      AppLog.instance.warning('Search', 'No front page from $source: $error');
      if (!ref.mounted || request != _request) return;
      state = ExploreState(
        failed: true,
        sections: before.sections,
        fetched: before.fetched,
      );
    }
  }
}

final exploreProvider = NotifierProvider<ExploreNotifier, ExploreState>(
  ExploreNotifier.new,
);

/// Names one page behind a front page: a section's whole list, or a mood.
typedef ExploreSectionPage = ({String extensionId, String section});

/// The sections of a page behind a front page, read once while it is open.
final exploreSectionPageProvider = FutureProvider.autoDispose
    .family<List<ExploreSection>, ExploreSectionPage>(
      (ref, page) async => _sectionsOf(
        await ref
            .watch(extensionChannelProvider)
            .exploreFeed(page.extensionId, section: page.section),
      ),
      retry: (_, _) => null,
    );
