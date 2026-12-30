import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/opening/opening_places.dart';
import '../motion.dart';
import '../theme/noc_palette.dart';

/// Square album artwork loaded from the on-device cache, with a neutral
/// placeholder when a track has none or the image can't be loaded.
class Artwork extends StatelessWidget {
  const Artwork({
    super.key,
    required this.path,
    required this.size,
    this.radius = 10,
  });

  /// Cached artwork file, or null when the track has no artwork.
  final String? path;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final path = this.path;
    final placeholder = _Placeholder(size: size);
    final cacheWidth = (size * MediaQuery.devicePixelRatioOf(context)).round();
    final isNetwork =
        path != null &&
        (path.startsWith('http://') || path.startsWith('https://'));
    final cover = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: path == null || path.isEmpty
            ? placeholder
            : isNetwork
            ? Image.network(
                path,
                fit: BoxFit.cover,
                cacheWidth: cacheWidth,
                gaplessPlayback: true,
                excludeFromSemantics: true,
                frameBuilder: _fadeIn,
                errorBuilder: (_, _, _) => placeholder,
              )
            : Image.file(
                File(path),
                fit: BoxFit.cover,
                // Decode at display size so a 3000px cover doesn't sit in memory.
                cacheWidth: cacheWidth,
                gaplessPlayback: true,
                excludeFromSemantics: true,
                frameBuilder: _fadeIn,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
    return path == null || path.isEmpty ? cover : OpeningPicture(child: cover);
  }
}

/// A cover fades in once it is decoded. One already in memory shows at once,
/// and so do covers built during a fast fling, which come many at a time.
Widget _fadeIn(
  BuildContext context,
  Widget child,
  int? frame,
  bool wasSynchronouslyLoaded,
) {
  if (wasSynchronouslyLoaded || MediaQuery.disableAnimationsOf(context)) {
    return child;
  }
  final flinging =
      Scrollable.recommendDeferredLoadingForContext(context) ||
      Scrollable.recommendDeferredLoadingForContext(
        context,
        axis: Axis.vertical,
      );
  return AnimatedOpacity(
    opacity: frame == null ? 0 : 1,
    duration: flinging ? Duration.zero : const Duration(milliseconds: 210),
    curve: const SpringCurve(frequency: 41.9, seconds: 0.21),
    child: child,
  );
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = context.noc;
    return ColoredBox(
      color: palette.glassSolid,
      child: LookIcon(
        CupertinoIcons.music_note,
        size: size * 0.45,
        color: palette.textTertiary,
      ),
    );
  }
}
