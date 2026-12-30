import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/material/look_icon.dart';

/// The heart on the player. It springs under a tap while red rises through
/// it, and lets go of the colour the same way.
class LikeButton extends ConsumerStatefulWidget {
  const LikeButton({super.key, required this.track, required this.iconSize});

  final Track track;
  final double iconSize;

  @override
  ConsumerState<LikeButton> createState() => _LikeButtonState();
}

class _LikeButtonState extends ConsumerState<LikeButton>
    with TickerProviderStateMixin {
  static const _red = Color(0xffff2d46);
  static const _spring = SpringDescription(
    mass: 1,
    stiffness: 420,
    damping: 15,
  );

  /// What the heart shows, ahead of the library while a tap is being saved.
  late bool _liked = widget.track.isFavorite;
  int _saving = 0;

  late final _fill = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    reverseDuration: const Duration(milliseconds: 200),
    value: _liked ? 1 : 0,
  );
  late final _bounce = AnimationController.unbounded(vsync: this, value: 1);

  @override
  void didUpdateWidget(LikeButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final liked = widget.track.isFavorite;
    if (oldWidget.track.id != widget.track.id) {
      // Another song: its heart is simply there.
      _liked = liked;
      _fill.value = liked ? 1 : 0;
      _bounce.value = 1;
    } else if (oldWidget.track.isFavorite != liked &&
        liked != _liked &&
        _saving == 0) {
      // Changed from elsewhere, such as the song's menu. The page is also
      // rebuilt with the old answer while a tap is on its way to the
      // library; that is no change.
      _show(liked);
    }
  }

  @override
  void dispose() {
    _fill.dispose();
    _bounce.dispose();
    super.dispose();
  }

  void _show(bool liked) {
    setState(() => _liked = liked);
    if (MediaQuery.disableAnimationsOf(context)) {
      _fill.value = liked ? 1 : 0;
      return;
    }
    liked ? _fill.forward() : _fill.reverse();
    // Pressed in, then let go: a like flies further than taking one back.
    _bounce.animateWith(
      SpringSimulation(_spring, liked ? 0.72 : 0.88, 1, liked ? 6 : 2),
    );
  }

  Future<void> _toggle() async {
    HapticFeedback.lightImpact();
    final track = widget.track.id;
    final liked = !_liked;
    _show(liked);
    _saving++;
    var saved = false;
    try {
      await ref
          .read(libraryRepositoryProvider)
          .setFavorite(track, favorite: liked);
      saved = true;
    } finally {
      _saving--;
      if (!saved && mounted && widget.track.id == track) {
        _show(widget.track.isFavorite);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    toggled: _liked,
    child: IconButton(
      tooltip: _liked ? tr('Remove from favourites') : tr('Add to favourites'),
      padding: EdgeInsets.zero,
      iconSize: widget.iconSize,
      color: Colors.white,
      onPressed: _toggle,
      icon: AnimatedBuilder(
        animation: Listenable.merge([_fill, _bounce]),
        builder: (context, _) {
          final level = Curves.easeOutCubic.transform(_fill.value);
          return Transform.scale(
            scale: _bounce.value,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // The outline goes as the red covers it.
                Opacity(
                  opacity: 1 - level,
                  child: const LookIcon(CupertinoIcons.heart),
                ),
                if (level > 0)
                  ClipRect(
                    clipper: _Rising(level),
                    child: const LookIcon(CupertinoIcons.heart_fill, color: _red),
                  ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

/// The lowest [level] of a picture, from none of it to all.
class _Rising extends CustomClipper<Rect> {
  const _Rising(this.level);

  final double level;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, size.height * (1 - level), size.width, size.height);

  @override
  bool shouldReclip(_Rising oldClipper) => oldClipper.level != level;
}
