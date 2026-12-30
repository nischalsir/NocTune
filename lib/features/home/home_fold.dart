// From Mornye (lib/screens/home_tab_edit.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: its own sections,
// for phones and tablets.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../../core/widgets/artwork.dart';
import '../../core/widgets/song_artwork.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/home_layout.dart';
import '../../third_party/mornye/material/app_sliver_header.dart';
import '../../third_party/mornye/material/expressive_button.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/material/material_layer.dart'
    hide playbackPositionProvider;
import '../../third_party/mornye/material/page_fold.dart';
import '../../third_party/mornye/material/player_artwork_theme.dart';
import '../../third_party/mornye/material/stage_songs.dart';
import '../../third_party/mornye/motion.dart' show MotionSpec;
import '../../third_party/mornye/onboarding/onboarding_motion.dart';
import '../../third_party/mornye/onboarding/onboarding_shapes.dart';
import '../../third_party/mornye/settings_rows.dart' show settingsGroupColor;
import '../../third_party/mornye/switch.dart';
import '../playback/playback_mapping.dart';
import '../settings/settings_controller.dart';
import 'home_layout_page.dart';
import 'home_mixes.dart';
import 'home_picks.dart';
import 'home_shortcuts.dart';
import 'home_stage_section.dart';
import 'material_home_sections.dart';
import 'recommended_page.dart';
import 'top_picks_shelf.dart';

/// How long a heading or a row is held before it comes loose.
const _homeFoldHold = Duration(milliseconds: 340);

/// How long the list stays once a section taken from the page is let go.
const _homeFoldRest = Duration(milliseconds: 420);

/// How far a finger goes before it moves the section rather than holds it.
const _homeFoldSlop = 12.0;

/// The style of a section's name on the page.
TextStyle? homeHeadingStyle(BuildContext context) {
  final theme = Theme.of(context);
  return theme.textTheme.titleLarge?.copyWith(
    color: theme.colorScheme.onSurface,
    fontWeight: FontWeight.w600,
  );
}

/// The sections that take a place in the list. The song to go on with is one
/// of the Top Picks while they show, the pins are among the Shortcuts, and
/// one that can't show on this device isn't offered.
List<HomePart> _listedOf(HomeLayout layout, {required bool online}) => [
  for (final part in layout.parts)
    if (switch (part) {
      HomePart.pins => false,
      HomePart.recentlyPlayed => !layout.shows(HomePart.topPicks),
      HomePart.recommended => online,
      _ => true,
    })
      part,
];

/// [layout] with its listed sections in the order of [listed]. The others
/// keep their places in the saved order.
HomeLayout _arranged(
  HomeLayout layout,
  List<HomePart> listed, {
  required bool online,
}) {
  final movable = _listedOf(layout, online: online).toSet();
  var next = 0;
  return layout.withOrder([
    for (final part in layout.parts)
      movable.contains(part) ? listed[next++] : part,
  ]);
}

class HomeFoldScope extends InheritedWidget {
  const HomeFoldScope({required this.fold, required super.child});

  final HomeFoldHostState fold;

  static HomeFoldHostState? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<HomeFoldScope>()?.fold;

  @override
  bool updateShouldNotify(HomeFoldScope oldWidget) => fold != oldWidget.fold;
}

/// The page in [child], which folds into the list that arranges it: from its
/// Edit Home button, or by a section's heading that is held and dragged.
class HomeFoldHost extends ConsumerStatefulWidget {
  const HomeFoldHost({required this.scroll, required this.child});

  /// The page's own scrolling.
  final ScrollController scroll;
  final Widget child;

  @override
  ConsumerState<HomeFoldHost> createState() => HomeFoldHostState();
}

class HomeFoldHostState extends ConsumerState<HomeFoldHost>
    with TickerProviderStateMixin {
  final _page = GlobalKey();
  final _list = GlobalKey();
  final _listScroll = ScrollController();
  FoldMotion? _motion;

  /// Back and Escape close the list through the route's own history.
  LocalHistoryEntry? _back;
  bool _opening = false;
  bool _visible = true;
  Timer? _rest;

  /// Where the finger is, and how far under its row's top it took it.
  Offset? _finger;
  double _grip = 0;

  /// Where it took the section, and the place that had in the list.
  Offset _taken = Offset.zero;
  int _place = 0;

  /// The finger took a section from the page, and has moved it since.
  bool _fromPage = false;
  bool _dragged = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    _visible = TickerMode.valuesOf(context).enabled;
    // A tab can leave under a finger. Undo that drag and finish the fold
    // so a muted ticker does not keep a picture of the page alive.
    if (!_visible) _release(cancelled: true);
    _motion?.still = !_visible || still;
  }

  @override
  void dispose() {
    _rest?.cancel();
    _motion?.dispose();
    _motion = null;
    final back = _back;
    _back = null;
    back?.remove();
    _listScroll.dispose();
    super.dispose();
  }

  List<HomePart> get _listed => _listedOf(
    ref.read(settingsProvider).homeLayout,
    online: ref.read(hasRecommendationsProvider),
  );

  static const _margin = EdgeInsets.fromLTRB(
    materialHomeInset,
    10,
    materialHomeInset,
    0,
  );

  static FoldForm _formOf(BuildContext context, double width) => FoldForm.of(
    width,
    textScale: MediaQuery.textScalerOf(context).scale(16) / 16,
    outer: context.tokens.radiusCard,
  );

  FoldedPage? _picture() => FoldedPage.of(
    _page,
    nameOf: (section) => describeHomePart(section).title,
  );

  void open([HomePart? taken]) {
    if (_motion != null || _opening) return;
    _opening = true;
    // After a frame nothing on the page waits to be painted.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _fold(taken))
      ..ensureVisualUpdate();
  }

  void _fold(HomePart? taken) {
    _opening = false;
    if (!mounted || !_visible) return;
    final box = _page.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final page = _picture();
    final motion = _motion = FoldMotion(
      this,
      form: _formOf(
        context,
        math.min(box.size.width - _margin.horizontal, FoldForm.maxWidth),
      ),
      order: _listed,
      still: MediaQuery.disableAnimationsOf(context),
      onClosed: _closed,
      onFrame: _scrollAlong,
    );
    final back = _back = LocalHistoryEntry(onRemove: _unfold);
    ModalRoute.of(context)?.addLocalHistoryEntry(back);
    setState(() => motion.fold(page));
    if (taken == null) {
      _pageToTop();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_motion == motion && _finger != null) {
          _grip = _formOf(context, FoldForm.maxWidth).height / 2;
          _place = motion.order.indexOf(taken);
          motion.hold(taken, _top);
        }
      });
    }
  }

  void close() => _back?.remove();

  /// The page opens again from its top. It goes there while the list covers
  /// it, but not under a finger: a heading that scrolls away loses its drag.
  void _pageToTop() {
    if (widget.scroll.hasClients) widget.scroll.jumpTo(0);
  }

  void _unfold() {
    _back = null;
    final motion = _motion;
    if (!mounted || motion == null || motion.closes) return;
    _rest?.cancel();
    _finger = null;
    motion.drop();
    _commit(motion);
    _pageToTop();
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted && _motion == motion) motion.unfold(_picture());
      })
      ..ensureVisualUpdate();
  }

  void _closed() {
    final motion = _motion;
    setState(() => _motion = null);
    WidgetsBinding.instance.addPostFrameCallback((_) => motion?.dispose());
  }

  void _commit(FoldMotion motion) {
    final order = motion.order;
    if (listEquals(_listed, order)) return;
    ref
        .read(settingsProvider.notifier)
        .setHomeLayout(
          _arranged(
            ref.read(settingsProvider).homeLayout,
            order,
            online: ref.read(hasRecommendationsProvider),
          ),
        );
  }

  /// The place in the list the finger holds its row at.
  double get _top => _inList(_finger!) - _grip;

  double _inList(Offset finger) {
    final list = _list.currentContext?.findRenderObject();
    return list is RenderBox ? list.globalToLocal(finger).dy : 0;
  }

  Offset _origin() {
    final list = _list.currentContext?.findRenderObject();
    return list is RenderBox
        ? list.localToGlobal(Offset.zero, ancestor: context.findRenderObject())
        : Offset.zero;
  }

  /// Takes [section] off the page by its heading, or off the list.
  void _grab(HomePart section, Offset finger, {required bool fromPage}) {
    final motion = _motion;
    if (!_visible || fromPage != (motion == null)) return;
    _rest?.cancel();
    _finger = _taken = finger;
    _fromPage = fromPage;
    _dragged = false;
    HapticFeedback.mediumImpact();
    if (motion == null) {
      open(section);
    } else {
      _grip = _inList(finger) - motion.topOf(section);
      _place = motion.order.indexOf(section);
      motion.hold(section, _top);
    }
  }

  void _drag(Offset finger) {
    if (_finger == null) return;
    _dragged |= (finger - _taken).distance > _homeFoldSlop;
    _finger = finger;
    _follow();
  }

  void _follow() {
    if (_motion?.move(_top) ?? false) {
      HapticFeedback.selectionClick();
    }
  }

  void _release({bool cancelled = false}) {
    if (_finger == null) return;
    _finger = null;
    final motion = _motion;
    if (motion != null) {
      // Held only, it goes back to where it was.
      final held = motion.held;
      if (held != null && !_dragged && !cancelled) motion.place(held, _place);
      motion.drop();
      if (cancelled) {
        motion.arrange(_listed);
      } else {
        _commit(motion);
      }
      _pageToTop();
    }
    // Moved, the section is where it should be. Held only, the list is what
    // was asked for.
    if (!cancelled && _fromPage && _dragged) {
      _rest = Timer(_homeFoldRest, close);
    }
  }

  void _nudge(HomePart section, int by) {
    final motion = _motion;
    if (motion == null) return;
    motion.place(section, motion.order.indexOf(section) + by);
    _commit(motion);
  }

  /// Scrolls a list longer than the page while a row is held at its edge.
  bool _scrollAlong(double seconds) {
    final finger = _finger;
    final box = context.findRenderObject();
    if (finger == null || box is! RenderBox || !_listScroll.hasClients) {
      return false;
    }
    const edge = 72.0;
    final at = box.globalToLocal(finger).dy;
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight + edge;
    final bottom =
        box.size.height - MediaQuery.paddingOf(context).bottom - edge;
    final pull = at > bottom
        ? math.min(1.0, (at - bottom) / edge)
        : at < top
        ? math.max(-1.0, (at - top) / edge)
        : 0.0;
    if (pull == 0) return false;
    if (seconds == 0) return true;
    final scroll = _listScroll.position;
    final to = (scroll.pixels + pull * 900 * seconds).clamp(
      scroll.minScrollExtent,
      scroll.maxScrollExtent,
    );
    if (to == scroll.pixels) return false;
    _listScroll.jumpTo(to);
    _follow();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      settingsProvider.select((s) => s.homeLayout),
      (_, _) => _motion?.arrange(_listed),
    );
    ref.listen(hasRecommendationsProvider, (_, _) => _motion?.arrange(_listed));
    final motion = _motion;
    final edits = motion != null;
    return HomeFoldScope(
      fold: this,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeFocus(
            excluding: edits,
            child: ExcludeSemantics(
              excluding: edits,
              child: IgnorePointer(
                ignoring: edits,
                child: RepaintBoundary(
                  key: _page,
                  child: TickerMode(enabled: !edits, child: widget.child),
                ),
              ),
            ),
          ),
          if (motion != null) _HomeFoldLayer(fold: this, motion: motion),
        ],
      ),
    );
  }
}

/// A drag of [child] that starts where a finger rests on it.
class _HomeFoldDrag extends StatelessWidget {
  const _HomeFoldDrag({
    super.key,
    required this.fold,
    required this.onGrab,
    this.atOnce = false,
    required this.child,
  });

  final HomeFoldHostState fold;
  final ValueChanged<Offset> onGrab;

  /// A finger needs no rest on it, as on a handle.
  final bool atOnce;
  final Widget child;

  static const _fingers = {
    PointerDeviceKind.touch,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.unknown,
  };

  @override
  Widget build(BuildContext context) {
    // Taken as soon as the list around it would scroll.
    final settings = MediaQuery.maybeGestureSettingsOf(context);
    void drags(DragGestureRecognizer drag) => drag
      ..gestureSettings = settings
      ..onStart = ((details) => onGrab(details.globalPosition))
      ..onUpdate = ((details) => fold._drag(details.globalPosition))
      ..onEnd = ((_) => fold._release())
      ..onCancel = (() => fold._release(cancelled: true));
    return Listener(
      onPointerCancel: (_) => fold._release(cancelled: true),
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        gestures: {
          if (atOnce)
            VerticalDragGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  VerticalDragGestureRecognizer
                >(
                  () =>
                      VerticalDragGestureRecognizer(supportedDevices: _fingers),
                  drags,
                )
          else
            LongPressGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  LongPressGestureRecognizer
                >(
                  () => LongPressGestureRecognizer(
                    duration: _homeFoldHold,
                    supportedDevices: _fingers,
                  ),
                  (press) => press
                    ..onLongPressStart = ((details) =>
                        onGrab(details.globalPosition))
                    ..onLongPressMoveUpdate = ((details) =>
                        fold._drag(details.globalPosition))
                    ..onLongPressEnd = ((_) => fold._release()),
                ),
        },
        child: child,
      ),
    );
  }
}

/// A section's heading, by which it can be taken to another place.
class HomeFoldHeading extends StatelessWidget {
  const HomeFoldHeading({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fold = HomeFoldScope.maybeOf(context);
    final section = FoldSection.maybeOf(context);
    if (fold == null || section == null) return child;
    return _HomeFoldDrag(
      fold: fold,
      onGrab: (finger) => fold._grab(section, finger, fromPage: true),
      child: child,
    );
  }
}

/// Shows [child] between two points of the fold.
class _HomeFoldFade extends StatelessWidget {
  const _HomeFoldFade({
    required this.motion,
    required this.from,
    required this.to,
    this.grows = false,
    required this.child,
  });

  final FoldMotion motion;
  final double from;
  final double to;
  final bool grows;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: motion.transition,
    child: child,
    builder: (context, child) {
      final shown = segment(motion.open, from, to);
      return Opacity(
        opacity: shown,
        child: Transform.scale(
          scale: grows ? mix(0.8, 1, shown) : 1,
          child: child,
        ),
      );
    },
  );
}

/// The list over the page, from the first frame of its fold to the last.
class _HomeFoldLayer extends ConsumerWidget {
  const _HomeFoldLayer({required this.fold, required this.motion});

  final HomeFoldHostState fold;
  final FoldMotion motion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final layout = ref.watch(settingsProvider.select((s) => s.homeLayout));
    final sections = _listedOf(
      layout,
      online: ref.watch(hasRecommendationsProvider),
    )..sort((a, b) => a.index.compareTo(b.index));
    final heading = homeHeadingStyle(context);
    final covered = [
      for (final section in sections)
        if (layout.shows(section) case final shown)
          (section, shown, _HomeFoldThumbs.of(ref, section, shown: shown)),
    ];

    final done = _HomeFoldFade(
      motion: motion,
      from: 0.4,
      to: 0.9,
      grows: true,
      child: ExpressiveButton(
        key: const ValueKey('home-edit-done'),
        onPressed: fold.close,
        style: const ButtonStyle(
          padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 24)),
        ),
        child: Text(tr('Done'), maxLines: 1),
      ),
    );
    final header = AppSliverHeader.tabRoot(
      title: tr('Edit Home'),
      markTitle: tr('Edit Home'),
      titleTrailing: done,
      titleTrailingWidth:
          _textWidth(context, tr('Done'), theme.textTheme.titleSmall) + 72,
    );

    final quiet = theme.textTheme.bodyMedium?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    final end = _HomeFoldFade(
      motion: motion,
      from: 0.6,
      to: 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 20, 8, 8),
            child: Text(
              tr(
                'Drag to reorder. A section with nothing to show stays off '
                'Home.',
              ),
              style: quiet,
            ),
          ),
          if (!layout.isDefault)
            ExpressiveButton(
              key: const ValueKey('home-reset'),
              text: true,
              style: TextButton.styleFrom(
                foregroundColor: colorScheme.onSurfaceVariant,
              ),
              onPressed: () => confirmHomeReset(context, ref),
              icon: const LookIcon(Icons.restart_alt),
              child: Text(tr('Reset Home')),
            ),
          const SizedBox(height: 24),
        ],
      ),
    );

    final list = SliverPadding(
      padding: HomeFoldHostState._margin,
      sliver: SliverToBoxAdapter(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = math.min(constraints.maxWidth, FoldForm.maxWidth);
            final form = HomeFoldHostState._formOf(context, width);
            motion.resize(form);
            return Align(
              alignment: AlignmentDirectional.topStart,
              child: SizedBox(
                width: width,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    KeyedSubtree(
                      key: fold._list,
                      child: FoldList(
                        motion: motion,
                        form: form,
                        headingSize: heading?.fontSize ?? 22,
                        ground: settingsGroupColor(context),
                        lifted: colorScheme.surfaceContainerHighest,
                        originOf: fold._origin,
                        rows: [
                          for (final (section, shown, covers) in covered)
                            (
                              section: section,
                              covers: math.min(covers.length, form.thumbs),
                              marks: covers.isNotEmpty
                                  ? math.min(covers.length, form.thumbs)
                                  : section == HomePart.shortcuts
                                  ? form.thumbs
                                  : 1,
                              name: _HomeFoldName(
                                section: section,
                                style: heading,
                              ),
                              thumbs: _HomeFoldThumbs(
                                section: section,
                                form: form,
                                covers: covers.take(form.thumbs).toList(),
                                shown: shown,
                              ),
                              controls: _HomeFoldControls(
                                fold: fold,
                                section: section,
                              ),
                            ),
                        ],
                      ),
                    ),
                    end,
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );

    return ListenableBuilder(
      listenable: motion.transition,
      builder: (context, child) => Opacity(
        opacity: motion.cover,
        child: IgnorePointer(ignoring: !motion.takesTouch, child: child),
      ),
      child: PlayerArtworkSurface(
        surface: colorScheme.surface,
        child: Material(
          type: MaterialType.transparency,
          child: Stack(
            fit: StackFit.expand,
            children: [
              FoldRest(motion: motion),
              CustomScrollView(
                key: const ValueKey('home-edit-list'),
                controller: fold._listScroll,
                slivers: [
                  ListenableBuilder(
                    listenable: motion.transition,
                    builder: (context, header) => SliverOpacity(
                      opacity: segment(motion.open, FoldForm.titleTurn, 0.5),
                      sliver: header,
                    ),
                    child: header,
                  ),
                  list,
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: MediaQuery.paddingOf(context).bottom,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HomeFoldName extends ConsumerWidget {
  const _HomeFoldName({required this.section, required this.style});

  final HomePart section;
  final TextStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = ref.watch(
      settingsProvider.select((s) => s.homeLayout.shows(section)),
    );
    // A hidden section reads as set aside.
    return ExcludeSemantics(
      child: Text(
        describeHomePart(section).title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: style?.copyWith(
          color: shown ? null : Theme.of(context).colorScheme.onSurfaceVariant,
          fontSize: FoldForm.nameSize,
          height: 1.25,
        ),
      ),
    );
  }
}

/// The handle and the switch of a row, which can be dragged by all of it.
class _HomeFoldControls extends ConsumerWidget {
  const _HomeFoldControls({required this.fold, required this.section});

  final HomeFoldHostState fold;
  final HomePart section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = ref.watch(
      settingsProvider.select((s) => s.homeLayout.shows(section)),
    );
    void show(bool visible) => ref
        .read(settingsProvider.notifier)
        .setHomeLayout(
          ref.read(settingsProvider).homeLayout.withVisible(section, visible),
        );
    void grab(Offset finger) => fold._grab(section, finger, fromPage: false);
    final words = WidgetsLocalizations.of(context);
    final name = describeHomePart(section).title;
    return Semantics(
      container: true,
      label: name,
      toggled: shown,
      onTap: () => show(!shown),
      customSemanticsActions: {
        CustomSemanticsAction(label: words.reorderItemUp): () =>
            fold._nudge(section, -1),
        CustomSemanticsAction(label: words.reorderItemDown): () =>
            fold._nudge(section, 1),
      },
      excludeSemantics: true,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _HomeFoldDrag(
            fold: fold,
            onGrab: grab,
            child: const SizedBox.expand(),
          ),
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: FoldForm.nameStart,
            child: _HomeFoldDrag(
              key: ValueKey('home-edit-grip-${section.name}'),
              fold: fold,
              atOnce: true,
              onGrab: grab,
              child: LookIcon(
                Icons.drag_handle,
                size: 22,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          PositionedDirectional(
            end: FoldForm.switchEnd,
            top: 0,
            bottom: 0,
            child: Center(
              child: MornyeSwitch(value: shown, onChanged: show),
            ),
          ),
        ],
      ),
    );
  }
}

IconData _iconOf(HomePart section) => switch (section) {
  HomePart.topPicks => Icons.auto_awesome_mosaic_outlined,
  HomePart.shortcuts => Icons.apps,
  HomePart.recentlyPlayed => Icons.play_circle_outline,
  HomePart.quickPlay => Icons.grid_view,
  HomePart.pins => Icons.push_pin_outlined,
  HomePart.recentlyAdded => Icons.library_add_outlined,
  HomePart.recommended => Icons.auto_awesome_outlined,
};

double _textWidth(BuildContext context, String text, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// The first covers of a section, small, or its icon.
class _HomeFoldThumbs extends ConsumerWidget {
  const _HomeFoldThumbs({
    required this.section,
    required this.form,
    required this.covers,
    required this.shown,
  });

  final HomePart section;
  final FoldForm form;
  final List<StageCover> covers;
  final bool shown;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final icons = covers.isNotEmpty
        ? const <IconData>[]
        : section == HomePart.shortcuts
        ? [
            for (final shortcut
                in ref.watch(homeShortcutsProvider).take(form.thumbs))
              shortcut.icon,
          ]
        : [_iconOf(section)];
    final motion = AppMotion.effects(context, MotionSpec.still);
    Widget at(int index, int count, Widget child) => PositionedDirectional(
      end: form.thumbAt(index, count) - FoldForm.thumb / 2,
      top: (form.height - FoldForm.thumb) / 2,
      width: FoldForm.thumb,
      height: FoldForm.thumb,
      child: AnimatedScale(
        scale: shown ? 1 : 0.8,
        duration: motion.duration,
        curve: motion.curve,
        child: child,
      ),
    );
    return ExcludeSemantics(
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: shown ? 1 : 0.38,
          duration: motion.duration,
          curve: motion.curve,
          child: Stack(
            children: [
              for (final (index, cover) in covers.indexed)
                at(
                  index,
                  covers.length,
                  ClipPath(
                    clipper: const _HomeFoldThumbShape(),
                    child: cover(context, FoldForm.thumb),
                  ),
                ),
              for (final (index, icon) in icons.indexed)
                at(
                  index,
                  icons.length,
                  Padding(
                    padding: const EdgeInsets.all(2),
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: colorScheme.surfaceContainerHighest,
                        shape: const CircleBorder(),
                      ),
                      child: LookIcon(
                        icon,
                        size: 15,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// What [section] shows first. One that asks the network is only read while
  /// Home shows it.
  static List<StageCover> of(
    WidgetRef ref,
    HomePart section, {
    required bool shown,
  }) {
    T? read<T>(ProviderListenable<AsyncValue<T>> provider) =>
        ref.watch(provider.select((s) => s.value));
    List<StageCover> songs(Iterable<Track>? tracks) => [
      for (final track in (tracks ?? const <Track>[]).take(FoldedPage.flights))
        (context, side) => SongArtwork(track, size: side, radius: 0),
    ];
    StageCover at(String? path) =>
        (context, side) => Artwork(path: path, size: side, radius: 0);
    StageCover? resume() {
      final item = ref.watch(currentMediaItemProvider.select((s) => s.value));
      return item == null ? null : at(artUriToPathOrUrl(item.artUri));
    }

    switch (section) {
      case HomePart.topPicks:
        final picks = topPicksOf(
          mixes: read(libraryMixesProvider) ?? const [],
          albums: read(homeDayAlbumsProvider) ?? const [],
          online: const [],
        );
        return [
          if (stageResumes(ref)) ?resume(),
          for (final pick in picks)
            ...switch (pick) {
              MixPick(:final view) => songs(view.tracks.take(1)),
              AlbumPick(:final album) => [at(album.artPath)],
              OnlinePick() => const <StageCover>[],
            },
        ].take(FoldedPage.flights).toList();
      case HomePart.quickPlay:
        return songs(read(homeQuickPicksProvider));
      case HomePart.recentlyAdded:
        return songs(read(recentlyAddedProvider));
      case HomePart.recentlyPlayed:
        return [?resume()];
      case HomePart.recommended when shown:
        return [
          for (final song in watchRecommendedSongs(
            ref,
          ).songs.take(FoldedPage.flights))
            at(song.coverUrl.isEmpty ? null : song.coverUrl),
        ];
      default:
        return const [];
    }
  }
}

class _HomeFoldThumbShape extends CustomClipper<Path> {
  const _HomeFoldThumbShape();

  @override
  Path getClip(Size size) => placePath(
    SoftShape.cookie9.path,
    size.width / 2,
    size.height / 2,
    size.shortestSide / 2,
  );

  @override
  bool shouldReclip(_HomeFoldThumbShape oldClipper) => false;
}
