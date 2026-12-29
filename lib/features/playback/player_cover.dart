import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../third_party/mornye/player_background.dart';
import 'playback_mapping.dart';

/// Side of the cover in the mini-player.
const kMiniPlayerCover = 38.0;

/// The playing track's cover at the size the player shows it, filling the
/// space it is given. It fades over to the next track's.
///
/// The mini-player's small picture, already decoded, stands in until the
/// large one is, so a player that opens never shows an empty cover.
class PlayerCover extends ConsumerWidget {
  const PlayerCover({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = artUriToPathOrUrl(
      ref.watch(currentMediaItemProvider.select((item) => item.value?.artUri)),
    );
    final motion = mornyePlayerPanelMotion(context);
    return AnimatedSwitcher(
      duration: motion.duration,
      switchInCurve: motion.curve,
      switchOutCurve: motion.leaving,
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      child: KeyedSubtree(key: ValueKey(path), child: _picture(context, path)),
    );
  }

  Widget _picture(BuildContext context, String? path) {
    if (path == null || path.isEmpty) return const _NoCover();
    final screen = MediaQuery.sizeOf(context);
    final pixels = MediaQuery.devicePixelRatioOf(context);
    final image = path.startsWith('http://') || path.startsWith('https://')
        ? NetworkImage(path) as ImageProvider
        : FileImage(File(path));
    Image at(double side, {Widget? until}) => Image(
      image: ResizeImage(image, width: (side * pixels).round()),
      fit: BoxFit.cover,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => const _NoCover(),
      frameBuilder: (_, child, frame, _) =>
          frame == null && until != null ? until : child,
    );
    return at(
      math.min(screen.width, screen.height),
      until: at(kMiniPlayerCover),
    );
  }
}

class _NoCover extends StatelessWidget {
  const _NoCover();

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFF5A5A5E),
    child: LayoutBuilder(
      builder: (context, box) => Icon(
        CupertinoIcons.music_note_2,
        size: box.biggest.shortestSide * 0.4,
        color: Colors.white.withValues(alpha: 0.6),
      ),
    ),
  );
}
