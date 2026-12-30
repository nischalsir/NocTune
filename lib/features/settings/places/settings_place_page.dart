// From Mornye (lib/screens/settings/places/settings_place_page.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in lib/third_party/mornye. Changed for NocTune:
// its own names and imports.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../third_party/mornye/material/bar_back_button.dart';
import '../../../third_party/mornye/material/grown_page_route.dart';
import '../../../third_party/mornye/material/material_layer.dart';
import '../../../third_party/mornye/material/material_motion_route.dart';
import '../../../third_party/mornye/settings_rows.dart';
import 'place_facts.dart';
import 'place_geometry.dart';
import '../../../third_party/mornye/material/status_icons.dart';
import 'place_motion.dart';
import 'place_parts.dart';
import 'place_pull.dart';
import 'place_tabs.dart';
import 'place_tile.dart';
import '../../../third_party/mornye/material/repainting_slide_transition.dart';
import '../../../third_party/mornye/material/settings_part_scope.dart';
import '../../../third_party/mornye/material/settings_place.dart';
import 'settings_place_route.dart';
import 'settings_place_search.dart';
import '../../../third_party/mornye/material/transition_tap_guard.dart';

part 'settings_place_upright.dart';

/// An open place of Settings: the picture of the part in view, the parts to
/// choose from and their options.
class SettingsPlacePage extends ConsumerStatefulWidget {
  const SettingsPlacePage({super.key, required this.route});

  final SettingsPlaceRoute route;

  @override
  ConsumerState<SettingsPlacePage> createState() => _SettingsPlacePageState();
}

class _SettingsPlacePageState extends ConsumerState<SettingsPlacePage>
    with TickerProviderStateMixin {
  SettingsPlaceRoute get _route => widget.route;
  Animation<double> get _opening => _route.opening;

  late final _barFade = _ControlFade(_opening.drive(_nameRamp));
  late final _rowFade = _ControlFade(_opening.drive(_rowsRamp));
  final _rowsReady = ValueNotifier(false);

  /// The groups of rows an upright page has laid out, null once it has all.
  final _groups = ValueNotifier<int?>(0);
  late final SettingsPlace _place = _route.place.value;
  late SettingsPart _part = _route.part ?? _place.parts.first;
  late String? _target = _route.target;

  /// Whether the style went to one without places, and the page with it.
  bool _left = false;

  /// The part an upright page lists: the one before while its rows leave.
  late SettingsPart _listed = _part;

  /// Counts the lists shown, so a new one starts with rows of its own.
  int _list = 0;

  final _scroll = ScrollController();
  late final _pull = PlacePull(_route);

  /// The seconds since the rows came in.
  late final _entrance = AnimationController(
    vsync: SteadyStartTicks(this, smoothGaps: true),
    upperBound: SettingsRowEntrance.seconds,
    duration: const Duration(milliseconds: 900),
  );

  /// The old rows leaving, before the new ones come in.
  late final _shown = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 90),
  );

  /// One part's picture taking the place of another's.
  late final _changing = AnimationController(
    vsync: SteadyStartTicks(this, smoothGaps: true),
    value: 1,
    duration: const Duration(milliseconds: 260),
  );
  PartChange? _change;

  /// How far a finger holds the picture to the side.
  final _drag = ValueNotifier<double>(0);
  double? _swipe;
  late final AnimationController _dragBack = AnimationController.unbounded(
    vsync: this,
  )..addListener(() => _drag.value = _dragBack.value);

  /// The button or field that the search grows out of.
  final _searchFrom = GlobalKey();

  bool get _still =>
      !MaterialMotionScope.allows(context, MaterialMotionTier.mid);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_still) return;
    if (!_entrance.isCompleted) _entrance.value = _entrance.upperBound;
    if (_changing.isAnimating) _changing.value = 1;
    if (_dragBack.isAnimating) _dragBack.value = 0;
    if (_shown.isAnimating) _shown.value = _listed == _part ? 1 : 0;
  }

  @override
  void initState() {
    super.initState();
    _route.onSearch = _search;
    _opening.addListener(_prepareRows);
    _prepareRows();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _enterRows(delay: _opening.isCompleted ? 0 : .12);
    });
  }

  // Give the tile its first motion before laying out an invisible list.
  // The rows only start fading in at .5, so each frame before takes one more
  // group. Do this once: a closing drag can reverse all the way back without
  // losing the controls or their state.
  void _prepareRows() {
    final open = _opening.value;
    final paced = _route.tiles != null && _target == null;
    if (paced && open < .04) return;
    _rowsReady.value = true;
    if (paced && open < .4) {
      _groups.value = _groups.value! + 1;
      return;
    }
    _opening.removeListener(_prepareRows);
    _groups.value = null;
  }

  @override
  void dispose() {
    _route.onSearch = null;
    _opening.removeListener(_prepareRows);
    _rowsReady.dispose();
    _groups.dispose();
    _barFade.dispose();
    _rowFade.dispose();
    _scroll.dispose();
    _entrance.dispose();
    _shown.dispose();
    _changing.dispose();
    _dragBack.dispose();
    _drag.dispose();
    super.dispose();
  }

  void _enterRows({double delay = 0}) {
    if (_still) {
      if (!_entrance.isCompleted) _entrance.value = _entrance.upperBound;
      return;
    }
    // Rows of a page that still grows wait for the room to be theirs.
    _entrance.duration = MotionPace.duration(
      Duration(milliseconds: 900 + (delay * 1000).round()),
    );
    unawaited(
      _entrance.animateTo(
        _entrance.upperBound,
        curve: Interval(delay / (.9 + delay), 1),
      ),
    );
  }

  /// Shows the picture of [part] in place of the one before it.
  void _setPart(SettingsPart part, {double? swipe}) {
    if (part == _part) return;
    final parts = _place.parts;
    // Capture the visible pictures before resetting the shared clock.
    // Each change also owns the callbacks that show the corresponding rows.
    final step = (parts.indexOf(part) - parts.indexOf(_part)).sign;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final change = PartChange(
      _part,
      part,
      rtl ? -step : step,
      _changing.view,
      interrupted: _changing.isAnimating ? _change : null,
      drag: swipe ?? 0,
    );
    // The outgoing pictures now carry the drag. A new one comes in from
    // its own side, independent of how far the finger travelled.
    if (swipe != null) _dragBack.value = 0;
    _change = change;
    setState(() => _part = part);
    if (_still) {
      _changing.value = 1;
    } else {
      _changing.duration = MotionPace.duration(
        const Duration(milliseconds: 260) * change.remaining,
      );
      unawaited(_changing.forward(from: 0));
    }
    ref.read(placeMotionProvider).wake(changed: true);
  }

  // The layout or available parts can change while the old rows fade or
  // before the new rows start rising. Neither callback owns the list then.
  void _settleRows() {
    _listed = _part;
    if (!_shown.isCompleted) _shown.value = 1;
    if (_change != null && _entrance.isDismissed) {
      _entrance.value = _entrance.upperBound;
    }
  }

  /// Opens [part] alone, as an upright page shows it.
  Future<void> _openPart(
    SettingsPart part, {
    double? swipe,
    String? target,
  }) async {
    if (part == _part) return;
    _setPart(part, swipe: swipe);
    final change = _change;
    if (_listed == part && target == null) {
      // The requested rows are still on screen. Let their fade turn back
      // without losing the scroll position or replaying their entrance.
      if (_still) {
        _shown.value = 1;
      } else {
        unawaited(_shown.forward());
        if (_entrance.isDismissed) _enterRows();
      }
      return;
    }
    if (!_still) {
      _shown.duration = MotionPace.duration(const Duration(milliseconds: 90));
      await _shown.reverse().orCancel.catchError((_) {});
      if (!mounted || _change != change) return;
    }
    // The head stays as small as it is, and grows back with the new rows.
    final kept = math.min(
      _scroll.hasClients ? _scroll.offset : 0.0,
      _headTravel,
    );
    setState(() {
      _list++;
      _listed = part;
      _target = target;
    });
    _shown.value = 1;
    _entrance.value = _still ? _entrance.upperBound : 0;
    if (_scroll.hasClients && _scroll.offset != kept) _scroll.jumpTo(kept);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _change != change) return;
      _enterRows();
      if (kept > 0 && target == null && _scroll.hasClients) _scrollTo(0);
    });
  }

  double get _headTravel =>
      PlaceHead(top: 0, phone: materialPhoneLayout(context)).travel;

  void _scrollTo(double offset) {
    final motion = AppMotion.surface(context);
    if (_still || motion.duration == Duration.zero) {
      _scroll.jumpTo(offset);
    } else {
      unawaited(
        _scroll.animateTo(
          offset,
          duration: motion.duration,
          curve: motion.curve,
        ),
      );
    }
  }

  void _cancelSwipe() {
    if (_swipe == null) return;
    _swipe = null;
    _settleDrag(_drag.value);
  }

  void _settleDrag(double from) {
    _dragBack.value = from;
    if (_still) {
      _dragBack.value = 0;
      return;
    }
    unawaited(
      _dragBack.animateWith(
        SpringSimulation(
          MotionPace.spring(
            SpringDescription.withDampingRatio(
              mass: 1,
              stiffness: 190,
              ratio: .8,
            ),
          ),
          from,
          0,
          0,
          snapToEnd: true,
        ),
      ),
    );
  }

  Future<void> _search() => openSettingsSearch(
    context,
    from: _searchFrom,
    onOpen: (place, {part, target}) {
      if (place != _place) {
        // A place belongs to its tile, so another one opens anew.
        unawaited(
          openSettingsPlace(
            context,
            place,
            part: part,
            target: target,
            tiles: _route.tiles,
            instead: true,
          ),
        );
      } else if (part != null && part != _part) {
        unawaited(_openPart(part, target: target));
      } else {
        setState(() {
          _target = target;
          if (target != null) _list++;
        });
      }
    },
  );

  bool _isBroad(SettingsPlace place) =>
      _route.tiles?.isBroad(place) ?? place.leads;

  /// The parts [place] has; one with nothing left to set stays as it was
  /// until it is closed.
  List<SettingsPart> _partsOf(SettingsPlace place, {bool watch = false}) {
    final parts = settingsPlaceParts(ref, place, watch: watch);
    return parts.isEmpty ? place.parts : parts;
  }

  @override
  Widget build(BuildContext context) {
    if (!materialRefreshedLayout(context)) {
      if (!_left) leaveSettingsPlaces(_route, part: _part);
      _left = true;
      return ColoredBox(color: Theme.of(context).colorScheme.surface);
    }
    _left = false;
    final parts = _partsOf(_place, watch: true);
    final facts = watchPlaceFacts(ref);
    // A part can go with the player that has it.
    if (!parts.contains(_part)) {
      _part = parts.first;
      _settleRows();
      _change = null;
    }
    return PlaceViewer(
      look: placeLookOf(context),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: statusIconsOver(Theme.of(context).colorScheme.surface),
        // A Scaffold of its own, so messages show over the page.
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(
                child: FadeTransition(
                  opacity: _opening.drive(const OpeningRamp(.15, .75)),
                  child: ColoredBox(
                    color: Theme.of(context).colorScheme.surface,
                  ),
                ),
              ),
              Listener(
                onPointerCancel: (_) {
                  _pull.release(null);
                  _cancelSwipe();
                },
                child: _PlaceUpright(page: this, parts: parts, facts: facts),
              ),
              if (defaultTargetPlatform != TargetPlatform.android)
                GrownPageEdgeBack(route: _route),
            ],
          ),
        ),
      ),
    );
  }

  /// The options of [part], as the slivers of a place.
  Widget _partSliver(SettingsPart part) => SettingsPartScope(
    part: part,
    entrance: _entrance,
    named: part.title,
    groups: _groups,
    child: settingsPartPage(part),
  );

  /// [child] with the row a search leads to marked.
  Widget _marked(Widget child) => _target == null
      ? child
      : SettingsSearchHighlightScope(targetLabel: _target!, child: child);
}

/// Where the opening shows the options and what belongs to them.
const _rowsRamp = OpeningRamp(.5, .95);

/// The place's name under or beside its picture.
const _nameRamp = OpeningRamp(.46, .85);

/// Only the first and last visible frames change which controls can be
/// reached. Keep the contents built while their opacity follows the page.
class _ControlFade extends ValueNotifier<bool> {
  _ControlFade(this.opacity) : super(opacity.value > 0) {
    opacity.addListener(_sync);
  }

  final Animation<double> opacity;

  void _sync() => value = opacity.value > 0;

  @override
  void dispose() {
    opacity.removeListener(_sync);
    super.dispose();
  }

  Widget fade({required Widget child}) => controls(
    child: FadeTransition(opacity: opacity, child: child),
  );

  Widget controls({
    required Widget child,
    bool sliver = false,
    bool current = true,
  }) => ValueListenableBuilder(
    valueListenable: this,
    child: child,
    builder: (context, visible, child) {
      final hidden = !visible || !current;
      return ExcludeFocus(
        excluding: hidden,
        child: sliver
            ? SliverTransitionTapGuard(ignoring: hidden, sliver: child)
            : TransitionTapGuard(ignoring: hidden, child: child),
      );
    },
  );
}
