// From Mornye (lib/widgets/player_playback_controls.dart and
// lib/widgets/playback_seek_slider.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// only the Material phone player's controls, fed by NocTune's player.

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart' hide playbackPositionProvider;
import '../../../core/audio_format.dart';
import '../../../core/tr.dart';
import '../../../features/playback/audio_capabilities.dart';
import '../../../features/playback/audio_info_sheet.dart';
import '../../../features/playback/player_host.dart';
import '../../../features/playback/playing_format.dart';
import '../../../features/playback/tempo_sheet.dart';
import 'expressive_button_group.dart';
import 'expressive_playback_transport.dart';
import 'expressive_pressable.dart';
import 'expressive_seek_track.dart';
import 'glyph_swap.dart';
import 'material_layer.dart';
import 'place_glide.dart';
import 'player_length_clock.dart';
import 'player_timeline_pill.dart';
import 'sleep_timer_pill.dart' show SleepPausedBadge;
import 'slider_hold.dart' show ScrubTime;
import 'turn_on_change.dart';
import 'up_next_stage.dart';

/// Keeps position reports inside the slider, below the bar's layout, theme
/// and any opening animation. A hidden player reads once until it returns.
Widget playerSeekSlider({
  required String? mediaId,
  required Duration duration,
  ValueNotifier<Duration?>? preview,
}) => _PlayerSeekSlider(mediaId: mediaId, duration: duration, preview: preview);

/// Keeps the handle's place from one song to the next, so it travels to the
/// start of the new one.
class _PlayerSeekSlider extends ConsumerStatefulWidget {
  const _PlayerSeekSlider({
    required this.mediaId,
    required this.duration,
    required this.preview,
  });

  final String? mediaId;
  final Duration duration;
  final ValueNotifier<Duration?>? preview;

  @override
  ConsumerState<_PlayerSeekSlider> createState() => _PlayerSeekSliderState();
}

class _PlayerSeekSliderState extends ConsumerState<_PlayerSeekSlider>
    with SingleTickerProviderStateMixin {
  late final PlaceGlide _place;

  @override
  void initState() {
    super.initState();
    _place = PlaceGlide(this);
  }

  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final _PlayerSeekSlider(:mediaId, :duration, :preview) = widget;
    final follow = TickerMode.valuesOf(context).enabled ? ref.watch : ref.read;
    final position = mediaId == null
        ? Duration.zero
        : follow(playbackPositionProvider);
    _place.follow(
      context,
      media: mediaId,
      position: position,
      duration: duration,
    );
    return _PlaybackSeekSlider(
      // A song's slider goes with it, and the finger on it.
      key: ValueKey(mediaId),
      position: position,
      duration: duration,
      place: _place,
      playing:
          follow(playbackPlayingProvider) && !follow(playbackLoadingProvider),
      onSeek: (target) {
        // A song can change before the next frame builds its controls.
        if (ref.read(currentMediaItemProvider).value?.id != mediaId) return;
        ref.read(musicPlayerControllerProvider).seek(target);
      },
      preview: preview,
    );
  }
}

/// Previews scrubbing locally and seeks once when the gesture ends.
class _PlaybackSeekSlider extends StatefulWidget {
  const _PlaybackSeekSlider({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    required this.preview,
    required this.playing,
    required this.place,
  });

  final Duration position;
  final Duration duration;
  final ValueChanged<Duration> onSeek;
  final ValueNotifier<Duration?>? preview;
  final bool playing;

  /// Where the handle is while it glides to a new [position].
  final PlaceGlide place;

  @override
  State<_PlaybackSeekSlider> createState() => _PlaybackSeekSliderState();
}

class _PlaybackSeekSliderState extends State<_PlaybackSeekSlider> {
  double? _previewMs;

  /// Whether a finger holds the track, which answers it.
  bool _held = false;

  void _hold(double value) {
    setState(() => _held = true);
    widget.place.held = true;
    widget.preview?.value = Duration(milliseconds: value.round());
  }

  void _preview(double value) {
    setState(() => _previewMs = value);
    widget.preview?.value = Duration(milliseconds: value.round());
  }

  void _letGo(double value) {
    widget.onSeek(Duration(milliseconds: value.round()));
    widget.preview?.value = null;
    widget.place.held = false;
    setState(() {
      _held = false;
      _previewMs = null;
    });
  }

  @override
  void dispose() {
    // The next song's line follows again, though this one's finger stayed.
    if (_held) {
      widget.place.held = false;
      final preview = widget.preview;
      final held = preview?.value;
      // This can happen during layout: tell the lyrics and times after it.
      // Whoever owns the preview may be gone by then.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // ignore: invalid_use_of_protected_member
        if (preview != null && preview.hasListeners && preview.value == held) {
          preview.value = null;
        }
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final durationMs = widget.duration.inMilliseconds;
    final enabled = durationMs > 0;
    final maxMs = enabled ? durationMs.toDouble() : 1.0;
    final place = widget.place;
    final previewMs = _previewMs;
    return ExpressiveSeekTrack(
      playing:
          widget.playing &&
          enabled &&
          widget.position < widget.duration &&
          previewMs == null,
      held: _held,
      child: MergeSemantics(
        child: Semantics(
          label: tr('Playback position'),
          child: ListenableBuilder(
            listenable: place,
            builder: (context, _) => Slider(
              value: enabled
                  ? (previewMs ?? place.value * maxMs).clamp(0, maxMs)
                  : 0,
              max: maxMs,
              semanticFormatterCallback: (value) =>
                  formatPlayerClock(value / 1000),
              onChangeStart: enabled ? _hold : null,
              onChanged: enabled ? _preview : null,
              onChangeEnd: enabled ? _letGo : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// The time played and the song's length at the line's ends. They keep
/// their row until the second or the scrub state changes.
Widget playerTimelineClocks({
  required Duration duration,
  required ValueListenable<Duration?> seekPreview,
  required TextStyle? style,
  required Widget center,
}) {
  int? shownSecond;
  bool? held;
  Widget? labels;
  Widget times(int seconds, bool scrubbing) {
    if (shownSecond == seconds && held == scrubbing) return labels!;
    held = scrubbing;
    shownSecond = seconds;
    return labels = Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        ScrubTime(
          formatPlayerClock(seconds),
          style: style,
          scrubbing: scrubbing,
          alignment: Alignment.centerLeft,
        ),
        Expanded(child: Center(child: center)),
        PlayerLengthClock(
          seconds: seconds,
          length: duration.inSeconds,
          format: formatPlayerClock,
          style: style,
          scrubbing: scrubbing,
        ),
      ],
    );
  }

  return ValueListenableBuilder<Duration?>(
    valueListenable: seekPreview,
    builder: (context, preview, _) => Consumer(
      builder: (context, ref, _) {
        final follow = preview == null && TickerMode.valuesOf(context).enabled
            ? ref.watch
            : ref.read;
        final seconds =
            preview?.inSeconds ?? follow(playerSecondsProvider) ?? 0;
        return times(seconds, preview != null);
      },
    ),
  );
}

/// The Material phone player's control shapes: a veil of the text colour
/// keeps the same step from whatever backdrop the cover gives.
Color playerControlFill(ColorScheme scheme) =>
    scheme.onSurface.withValues(alpha: 0.16);

/// [scheme] with the phone footer's pill colours: [playerControlFill] at
/// rest, and a deeper veil of the accent when selected, short of the play
/// button's solid fill.
ColorScheme playerControlScheme(ColorScheme scheme) {
  final selected = scheme.primary.withValues(alpha: 0.4);
  // A gray cover's white accent turns the veil pale in dark mode; the icon
  // that reads best on it there is the accent's dark one.
  final plain = Color.alphaBlend(selected, scheme.surface);
  return scheme.copyWith(
    surfaceContainerHigh: playerControlFill(scheme),
    primaryContainer: selected,
    onPrimaryContainer:
        _contrast(scheme.onSurface, plain) >=
            _contrast(scheme.onPrimaryContainer, plain)
        ? scheme.onSurface
        : scheme.onPrimaryContainer,
  );
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05;
  final y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

/// The timeline with its times and pills, and the transport under it.
class PlayerPlaybackControls extends ConsumerWidget {
  const PlayerPlaybackControls({
    super.key,
    required this.mediaId,
    required this.duration,
    required this.seekPreview,
    required this.colorScheme,
    this.compact = false,
    this.phoneLayout = false,
  });

  final String mediaId;
  final Duration duration;
  final ValueNotifier<Duration?> seekPreview;
  final ColorScheme colorScheme;
  final bool compact;

  /// The phone player held upright: the transport across the content column
  /// and pills under the timeline without a solid fill.
  final bool phoneLayout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(musicPlayerControllerProvider);
    final playing = ref.watch(playbackPlayingProvider);
    final loading = ref.watch(playbackLoadingProvider);
    // Over the artwork the pills take a veil of the text colour, not a
    // solid fill.
    final pillFill = phoneLayout
        ? colorScheme.onSurface.withValues(alpha: 0.08)
        : colorScheme.surfaceContainerHigh;
    final badges = ref.watch(playerPausedBySleepProvider)
        ? SleepPausedBadge(
            colorScheme: colorScheme,
            fill: phoneLayout ? pillFill : null,
            height: 48,
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: _QualityBadge(colorScheme: colorScheme, fill: pillFill),
              ),
              PlayerTempoPill(colorScheme: colorScheme, fill: pillFill),
            ],
          );
    final transport = ExpressivePlaybackTransport(
      colorScheme: colorScheme,
      playing: playing,
      loading: loading,
      compact: compact,
      fill: true,
      sideFill: phoneLayout ? playerControlFill(colorScheme) : null,
      playTooltip: playing ? tr('Pause') : tr('Play'),
      previousTooltip: tr('Previous track'),
      nextTooltip: tr('Next track'),
      onPlayPause: () => controller.togglePlayPause(playing),
      onPrevious: controller.previous,
      onNext: controller.next,
      wrapButton: (slot, button) => slot == 1
          ? UpNextPart(role: UpNextPartRole.play, corner: 28, child: button)
          : button,
    );
    // Time runs left to right in every language: the timeline and the
    // transport keep their order in right-to-left layouts.
    final controls = Directionality(
      textDirection: TextDirection.ltr,
      child: Column(
        children: [
          // Position ticks repaint only the timeline.
          RepaintBoundary(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  SliderTheme(
                    data: SliderThemeData(
                      trackHeight: 4,
                      activeTrackColor: colorScheme.primary,
                      // It matches the volume slider's inactive track.
                      inactiveTrackColor: colorScheme.secondaryContainer,
                      thumbColor: colorScheme.primary,
                      // A 7dp thumb was hard to grab; 10dp with a 24dp overlay
                      // gives the drag gesture a full-size target.
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 10,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 24,
                      ),
                    ),
                    child: UpNextPart(
                      role: UpNextPartRole.seek,
                      child: playerSeekSlider(
                        mediaId: mediaId,
                        duration: duration,
                        preview: seekPreview,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: playerTimelineClocks(
                      duration: duration,
                      seekPreview: seekPreview,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: colorScheme.onSurfaceVariant),
                      center: badges,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: compact ? 8 : 24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: transport,
          ),
        ],
      ),
    );
    // A phone slides and fades the whole row during a player drag. Keep its
    // buttons painted while the timeline still updates independently.
    return phoneLayout ? RepaintBoundary(child: controls) : controls;
  }
}

enum PlayerPlaybackMode { repeat, shuffle }

/// The state and action of [mode], watched by the button that shows it.
({bool selected, IconData icon, String tooltip, VoidCallback onPressed})
watchPlaybackMode(WidgetRef ref, PlayerPlaybackMode mode) {
  final controller = ref.read(musicPlayerControllerProvider);
  switch (mode) {
    case PlayerPlaybackMode.shuffle:
      final on = ref.watch(
        playbackStateProvider.select(
          (state) => state.value?.shuffleMode == AudioServiceShuffleMode.all,
        ),
      );
      return (
        selected: on,
        icon: Icons.shuffle,
        tooltip: on ? tr('Shuffle on') : tr('Play in order'),
        onPressed: () => controller.setShuffle(!on),
      );
    case PlayerPlaybackMode.repeat:
      final repeat = ref.watch(
        playbackStateProvider.select(
          (state) => state.value?.repeatMode ?? AudioServiceRepeatMode.none,
        ),
      );
      return (
        selected: repeat != AudioServiceRepeatMode.none,
        icon: repeat == AudioServiceRepeatMode.one
            ? Icons.repeat_one
            : Icons.repeat,
        tooltip: switch (repeat) {
          AudioServiceRepeatMode.one => tr('Repeat one'),
          AudioServiceRepeatMode.none => tr('Repeat off'),
          _ => tr('Repeat all'),
        },
        onPressed: () => controller.setRepeatMode(switch (repeat) {
          AudioServiceRepeatMode.none => AudioServiceRepeatMode.all,
          AudioServiceRepeatMode.all => AudioServiceRepeatMode.one,
          _ => AudioServiceRepeatMode.none,
        }),
      );
  }
}

/// Shuffle and repeat as one connected button group in the player's footer:
/// round outer ends, small inner corners and a hairline gap. A selected
/// segment fills its own shape instead of morphing, and a pressed one widens
/// while the other yields.
class PlayerPlaybackModeToolbar extends StatefulWidget {
  const PlayerPlaybackModeToolbar({
    super.key,
    required this.colorScheme,
    this.width = segmentWidth,
  });

  /// Width of each segment at rest; the footer's lone buttons match it.
  static const segmentWidth = 56.0;

  final ColorScheme colorScheme;

  /// Width of each segment, narrower than [segmentWidth] on a narrow footer.
  final double width;

  @override
  State<PlayerPlaybackModeToolbar> createState() =>
      _PlayerPlaybackModeToolbarState();
}

class _PlayerPlaybackModeToolbarState extends State<PlayerPlaybackModeToolbar>
    with ExpressivePressSquish {
  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final height = tokens.minTouchTarget;
    final outer = Radius.circular(height / 2);
    final inner = Radius.circular(tokens.radiusThumb);
    Widget slot(int index, PlayerPlaybackMode mode, BorderRadiusGeometry ends) {
      final pressed = pressedIndex;
      final width = pressed == null
          ? widget.width
          : widget.width *
                (pressed == index ? 1 + squishRatio : 1 - squishRatio);
      final motion = pressMotion;
      return pressSlot(
        index,
        TweenAnimationBuilder<double>(
          tween: Tween(end: width),
          duration: motion.duration,
          curve: motion.curve,
          builder: (context, width, segment) =>
              SizedBox(width: width, height: height, child: segment),
          child: _PlaybackModeSegment(
            mode: mode,
            colorScheme: widget.colorScheme,
            borderRadius: ends,
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        slot(
          0,
          PlayerPlaybackMode.shuffle,
          BorderRadiusDirectional.horizontal(start: outer, end: inner),
        ),
        const SizedBox(width: 2),
        slot(
          1,
          PlayerPlaybackMode.repeat,
          BorderRadiusDirectional.horizontal(start: inner, end: outer),
        ),
      ],
    );
  }
}

class _PlaybackModeSegment extends ConsumerWidget {
  const _PlaybackModeSegment({
    required this.mode,
    required this.colorScheme,
    required this.borderRadius,
  });

  final PlayerPlaybackMode mode;
  final ColorScheme colorScheme;
  final BorderRadiusGeometry borderRadius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:selected, :icon, :tooltip, :onPressed) = watchPlaybackMode(
      ref,
      mode,
    );
    final shape = RoundedRectangleBorder(borderRadius: borderRadius);
    final motion = AppMotion.effectsFast(
      context,
      AppMotionSpec(
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 150),
        Curves.easeOut,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: tooltip,
      excludeSemantics: true,
      onTap: onPressed,
      child: Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: selected ? 1 : 0),
          duration: motion.duration,
          curve: motion.curve,
          builder: (context, fill, _) => Material(
            color: Color.lerp(
              colorScheme.surfaceContainerHigh,
              colorScheme.primaryContainer,
              fill,
            ),
            shape: shape,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: shape,
              onTap: onPressed,
              child: Center(
                // It turns once when switched on; repeat's glyph pops when
                // it changes between all and one.
                child: TurnOnChange(
                  value: selected,
                  when: (_, on) => on == true,
                  child: GlyphSwap(
                    value: icon,
                    child: AppIcon(
                      icon,
                      size: 24,
                      color: Color.lerp(
                        colorScheme.onSurfaceVariant,
                        colorScheme.onPrimaryContainer,
                        fill,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What the playing audio is. A tap shows the rest.
///
/// "Lossless" is only claimed for audio confirmed lossless by its contents,
/// and "Dolby Atmos" only on a device that reports a decoder for it.
class _QualityBadge extends ConsumerWidget {
  const _QualityBadge({required this.colorScheme, required this.fill});

  final ColorScheme colorScheme;
  final Color fill;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = watchPlayingQuality(ref);
    final badges = formatBadges(
      track?.codec,
      deviceDecodesAtmos: ref.watch(deviceDecodesAtmosProvider).value ?? false,
    );
    final text = track == null
        ? null
        : qualityBadgeLabel(track, atmos: badges.atmos);
    final fade = AppMotion.effects(
      context,
      AppMotionSpec(
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        Curves.easeOut,
      ),
    );
    // The file can name its format after the song shows, or not at all: the
    // pill fades in its own room, and nothing around it moves.
    return ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: PlayerTimelinePillBox.heightOf(context),
      ),
      child: AnimatedSwitcher(
        duration: fade.duration,
        switchInCurve: fade.curve,
        switchOutCurve: fade.leaving,
        // A leaving label still names the last song. Its tap would already
        // open the next song's info.
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.center,
          children: [
            for (final child in [...previous, ?current])
              IgnorePointer(
                key: child.key,
                ignoring: child != current,
                child: ExcludeSemantics(
                  excluding: child != current,
                  child: child,
                ),
              ),
          ],
        ),
        child: text == null || text.isEmpty
            ? const SizedBox.shrink()
            : _TimelinePill(
                key: ValueKey(text),
                icon: Icons.graphic_eq,
                text: text,
                label: tr('Audio info'),
                color: colorScheme.onSurfaceVariant,
                fill: fill,
                onTap: () => showAudioInfo(context),
              ),
      ),
    );
  }
}

/// The playing song's speed and pitch, while they are changed.
class PlayerTempoPill extends ConsumerWidget {
  const PlayerTempoPill({super.key, required this.colorScheme, this.fill});

  final ColorScheme colorScheme;
  final Color? fill;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tempo = ref.watch(currentTempoProvider);
    final own = ref.watch(ownTempoProvider) != null;
    if (tempo.speed == 1 && tempo.pitch == 0 && !own) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: _TimelinePill(
        icon: Icons.speed,
        text: [
          // A song kept at normal speed still names its speed.
          if (tempo.speed != 1 || tempo.pitch == 0) speedLabel(tempo.speed),
          if (tempo.pitch != 0) pitchLabel(tempo.pitch),
        ].join(' · '),
        end: own ? Icons.push_pin_outlined : null,
        label: [
          tr('Speed and pitch'),
          if (own) tr('Remembered for this song'),
          ?tempoSummary(tempo),
        ].join(', '),
        color: colorScheme.onSurfaceVariant,
        fill: fill ?? colorScheme.surfaceContainerHigh,
        onTap: () => showTempoSheet(context),
      ),
    );
  }
}

/// A small pill under the timeline, in a finger's room.
class _TimelinePill extends StatelessWidget {
  const _TimelinePill({
    super.key,
    required this.icon,
    required this.text,
    required this.label,
    required this.color,
    required this.fill,
    required this.onTap,
    this.end,
  });

  final IconData icon;
  final String text;
  final String label;
  final Color color;
  final Color fill;
  final VoidCallback onTap;
  final IconData? end;

  static final _radius = BorderRadius.circular(20);

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    value: text,
    excludeSemantics: true,
    onTap: onTap,
    child: Tooltip(
      message: label,
      excludeFromSemantics: true,
      // It gives under a press.
      child: PhonePressable(
        builder: (context, onPress) => Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: _radius,
            onTap: onTap,
            onHighlightChanged: onPress,
            child: PlayerTimelinePillBox(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(color: fill, borderRadius: _radius),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppIcon(icon, size: 14, color: color),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontSize: 12,
                          color: color,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                    if (end case final end?) ...[
                      const SizedBox(width: 4),
                      AppIcon(end, size: 12, color: color),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
