import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/play_pause_icon.dart';
import '../../core/widgets/press_scale.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/library_rows.dart';

/// Opens a track's actions from [anchor]: the row that was held, or, when
/// [button] is true, the row's menu button.
typedef TrackMenuOpener = void Function(
  BuildContext anchor, {
  required bool button,
});

/// One row in a track list.
class TrackTile extends StatelessWidget {
  const TrackTile({
    super.key,
    required this.track,
    required this.onTap,
    this.onMenu,
    this.isCurrent = false,
    this.playButton = false,
    this.playing = false,
    this.onPlayPause,
    this.action,
    this.number,
    this.showArtist = true,
    this.selected,
  });

  final Track track;
  final VoidCallback onTap;

  /// Opens the track's actions, from the menu button or by pressing and
  /// holding the row. There is neither when null.
  final TrackMenuOpener? onMenu;

  /// End the row with a round play button in place of the menu button. The
  /// menu is then reached by pressing and holding only.
  final bool playButton;

  /// Whether this is the track loaded in the player right now.
  final bool isCurrent;

  /// Whether the player is playing right now.
  final bool playing;

  /// Pauses the player, or carries on from where it paused. When given, the
  /// round button on the current track's row does this, and shows which,
  /// in place of starting the track again.
  final VoidCallback? onPlayPause;

  /// Ends the row in place of the menu button, such as a download button.
  final Widget? action;

  /// Shown in place of the cover, on an album's own page, where the track's
  /// length follows its title. Zero for a track that has none.
  final int? number;

  /// The line under the title.
  final bool showArtist;

  /// Whether the row is picked, while songs are being selected. Null
  /// otherwise. The row then ends in nothing: a tap picks it.
  final bool? selected;

  /// How tall a row with a cover is, for lists that need to know.
  static double extentOf(BuildContext context) {
    final lines = MediaQuery.textScalerOf(context).scale(50);
    return (lines > 56 ? lines : 56) + 28;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme;
    final number = this.number;
    final selected = this.selected;
    final selecting = selected != null;
    final action = selecting ? null : this.action;
    final onMenu = selecting ? null : this.onMenu;
    final playButton = this.playButton && !selecting;
    final menuButton = onMenu != null && !playButton && action == null;
    final pauses = isCurrent && onPlayPause != null;

    Widget play(Widget icon) => PressScale(
      child: SizedBox.square(
        dimension: 48,
        child: Center(
          child: Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.primary,
            ),
            child: icon,
          ),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Material(
        color: selected ?? false
            ? colors.primary.withValues(alpha: 0.12)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          selected: selected,
          child: InkWell(
            onTap: onTap,
            onLongPress: onMenu == null
                ? null
                : () => onMenu(context, button: false),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  12,
                  number == null
                      ? 12
                      : showArtist
                      ? 8
                      : 0,
                  playButton || action != null || menuButton ? 6 : 12,
                  number == null
                      ? 12
                      : showArtist
                      ? 8
                      : 0,
                ),
                child: Row(
                  children: [
                    if (selected != null) ...[
                      MornyeSelectionCircle(checked: selected),
                      const SizedBox(width: 12),
                    ],
                    if (number == null)
                      Artwork(path: track.artPath, size: 56, radius: 8)
                    else
                      SizedBox(
                        width: 24,
                        child: Text(
                          number == 0 ? '–' : '$number',
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.visible,
                          style: text.bodyMedium?.copyWith(
                            color: isCurrent
                                ? colors.primary
                                : colors.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            spacing: 8,
                            children: [
                              Flexible(
                                child: Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: text.bodyLarge?.copyWith(
                                    fontWeight: FontWeight.w500,
                                    color: isCurrent ? colors.primary : null,
                                  ),
                                ),
                              ),
                              if (number != null &&
                                  track.duration > Duration.zero)
                                Text(
                                  formatDuration(track.duration),
                                  style: text.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                          if (showArtist) ...[
                            const SizedBox(height: 2),
                            Text(
                              track.displayArtist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (playButton)
                      if (pauses)
                        // Unlike the row, which starts the track again.
                        Semantics(
                          container: true,
                          button: true,
                          label: playing ? 'Pause' : 'Play',
                          child: GestureDetector(
                            onTap: onPlayPause,
                            child: play(
                              PlayPauseIcon(
                                playing: playing,
                                size: 18,
                                color: colors.onPrimary,
                              ),
                            ),
                          ),
                        )
                      else
                        // The row plays on a tap as well, so to assistive
                        // technology this is one control, not two.
                        ExcludeSemantics(
                          child: GestureDetector(
                            onTap: onTap,
                            child: play(
                              Icon(
                                CupertinoIcons.play_fill,
                                size: 18,
                                color: colors.onPrimary,
                              ),
                            ),
                          ),
                        ),
                    ?action,
                    if (menuButton)
                      Builder(
                        builder: (anchor) => IconButton(
                          tooltip: 'More for ${track.title}',
                          onPressed: () => onMenu(anchor, button: true),
                          icon: Icon(
                            CupertinoIcons.ellipsis,
                            size: 18,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
