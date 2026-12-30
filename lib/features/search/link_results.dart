import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tr.dart';
import '../../third_party/mornye/search_rows.dart';
import '../extensions/extension_actions.dart';
import '../extensions/extension_controller.dart';
import '../extensions/extension_models.dart';
import 'online_results.dart';

final _link = RegExp(r'https?://\S+|spotify:\w+:\w+', caseSensitive: false);

/// The link that [text] is, or null for words to search for.
String? linkOf(String text) {
  final match = _link.matchAsPrefix(text.trim());
  return match != null && match.end == text.trim().length ? match[0] : null;
}

/// What to search for with [text] from the clipboard: the link in it, as
/// apps share one with words around it, or else its first line.
String searchFromClipboard(String text) =>
    _link.firstMatch(text)?[0] ?? text.trim().split('\n').first.trim();

final _openedLinkProvider = FutureProvider.autoDispose
    .family<OpenedLink?, String>(
      (ref, link) => ref.watch(extensionChannelProvider).openLink(link),
      retry: (_, _) => null,
    );

/// The songs behind a link, from the extension that knows it.
class LinkResults extends ConsumerWidget {
  const LinkResults({super.key, required this.link});

  final String link;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final opened = ref.watch(_openedLinkProvider(link));
    if (opened.isLoading) {
      return SliverToBoxAdapter(
        child: MornyeSearchSkeleton(label: tr('Opening the link…')),
      );
    }
    if (opened.hasError) {
      return SliverToBoxAdapter(
        child: MornyeSearchError(
          title: tr("Couldn't open the link"),
          message: extensionError(opened.error!),
          onRetry: () => ref.invalidate(_openedLinkProvider(link)),
        ),
      );
    }
    final found = opened.value;
    if (found == null) {
      return MornyeSearchMessage(
        icon: CupertinoIcons.link,
        title: tr('Nothing found'),
        message: tr(
          'No extension could open this link. Check that the one for it is '
          'installed and on.',
        ),
      );
    }
    final songs = [
      for (final item in found.tracks)
        if (item.isTrack) item,
    ];
    final collections = [
      for (final item in found.tracks)
        if (!item.isTrack) item,
    ];
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: MornyeResultHeading(
            found.name.isEmpty ? tr('From the link') : found.name,
          ),
        ),
        if (collections.isNotEmpty)
          MornyeResultCard(
            itemCount: collections.length,
            itemBuilder: (context, index) =>
                OnlineCollectionRow(result: collections[index]),
          ),
        if (songs.isNotEmpty)
          MornyeResultCard(
            itemCount: songs.length,
            itemBuilder: (context, index) =>
                OnlineSongRow(result: songs[index], queue: songs),
          ),
      ],
    );
  }
}
