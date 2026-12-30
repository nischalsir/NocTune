import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/tr.dart';
import '../../core/widgets/play_pause_icon.dart';
import '../../core/widgets/press_scale.dart';
import '../../core/widgets/song_artwork.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/library_rows.dart';
import '../../third_party/mornye/material/look_icon.dart';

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
    this.onPlay,
    this.onPlayPause,
    this.action,
    this.number,
    this.showArtist = true,
    this.detail,
    this.length,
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

  /// What the round button does where a tap on the row does something else
  /// than play the track.
  final VoidCallback? onPlay;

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

  /// Shown in place of the cover, on an album's own page. Zero for a track
  /// that has none.
  final int? number;

  /// Whether the artist is under the title.
  final bool showArtist;

  /// A few words about the file under the title, after the artist.
  final String? detail;

  /// The track's length, after its title.
  final String? length;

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
    final underTitle = showArtist || detail != null;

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
                      : underTitle
                      ? 8
                      : 0,
                  playButton || action != null || menuButton ? 6 : 12,
                  number == null
                      ? 12
                      : underTitle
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
                      SongArtwork(track, size: 56, radius: 8)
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
                              if (length case final length?)
                                Text(
                                  length,
                                  style: text.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                          if (underTitle) ...[
                            const SizedBox(height: 2),
                            _UnderTitle(
                              artist: showArtist ? track.displayArtist : null,
                              detail: detail,
                              between: number == null ? ' · ' : ' • ',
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
                          label: playing ? tr('Pause') : tr('Play'),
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
                        // Where the row plays on a tap as well, this is one
                        // control to assistive technology, not two.
                        Semantics(
                          container: onPlay != null,
                          button: onPlay != null,
                          label: onPlay == null ? null : tr('Play'),
                          excludeSemantics: onPlay == null,
                          child: GestureDetector(
                            excludeFromSemantics: onPlay == null,
                            onTap: onPlay ?? onTap,
                            child: play(
                              LookIcon(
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
                          tooltip: tr('More for {track}', {'track': track.title}),
                          onPressed: () => onMenu(anchor, button: true),
                          icon: LookIcon(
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

/// The artist and a few words about the file on one line. The artist keeps
/// at least half of it.
class _UnderTitle extends StatelessWidget {
  const _UnderTitle({
    required this.artist,
    required this.detail,
    required this.between,
    required this.style,
  });

  final String? artist;
  final String? detail;
  final String between;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    Widget line(String text) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    final (artist, detail) = (this.artist, this.detail);
    if (artist == null || detail == null) return line(artist ?? detail!);
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          Flexible(child: line(artist)),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth / 2),
            child: line('$between$detail'),
          ),
        ],
      ),
    );
  }
}
