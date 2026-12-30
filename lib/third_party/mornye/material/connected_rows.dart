// From Mornye (lib/widgets/settings_group.dart and
// settings_reveal_group.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// only the phone's Material style, with every group's rows on one path.

import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../settings_rows.dart';
import 'control_surface.dart';
import 'expressive_pressable.dart';
import 'fold_away.dart';
import 'material_layer.dart';
import 'settings_part_scope.dart';
import 'transition_tap_guard.dart';

/// Corners of one row in an expressive connected list: the card radius at the
/// [first] and [last] ends of the run, tight corners between rows.
BorderRadius connectedRowRadius(
  BuildContext context, {
  required bool first,
  required bool last,
}) {
  final outer = Radius.circular(context.tokens.radiusCard);
  const inner = Radius.circular(4);
  return BorderRadius.vertical(
    top: first ? outer : inner,
    bottom: last ? outer : inner,
  );
}

/// The press of the connected row box around [context], for a custom row's
/// `InkWell.onHighlightChanged`: the box gives under the finger. Null outside
/// such a box.
ValueChanged<bool>? settingsRowPress(BuildContext context) =>
    context.getInheritedWidgetOfExactType<_RowPressScope>()?.onPress;

/// A custom row in a connected box, such as a song or a category row: the
/// box gives under a finger on it at once, unless the finger is on a
/// control of the row's own. Outside such a box [child] is as it is.
class ConnectedRowPress extends StatelessWidget {
  const ConnectedRowPress({
    super.key,
    required this.enabled,
    required this.child,
  });

  /// Whether a tap on the row does anything, so a finger presses it.
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final press = settingsRowPress(context);
    if (press == null) return child;
    return PressTracker(
      enabled: enabled,
      yieldToInnerControls: true,
      onHighlightChanged: press,
      child: child,
    );
  }
}

/// The box of one connected row built by hand, holding a custom row with an
/// ink of its own: it gives under the finger as a [ConnectedGroupRow] does.
class ConnectedRowBox extends StatelessWidget {
  const ConnectedRowBox({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      _PressableRowBox(child: ConnectedRowPress(enabled: true, child: child));
}

class _RowPressScope extends InheritedWidget {
  const _RowPressScope({required this.onPress, required super.child});

  final ValueChanged<bool> onPress;

  @override
  bool updateShouldNotify(_RowPressScope oldWidget) => false;
}

/// A row's ink surface: in a connected box the box gives under the press,
/// elsewhere in the Material look the row itself gives.
class GivingRow extends StatelessWidget {
  const GivingRow({super.key, required this.enabled, required this.builder});

  /// Whether a tap on the row does anything, so a finger presses it.
  final bool enabled;
  final Widget Function(ValueChanged<bool>? onPress) builder;

  /// The row's ink, pressed by the finger at once, even in a scroll view,
  /// unless the finger is on a control of the row's own.
  Widget _tracked(ValueChanged<bool>? onPress) => onPress == null
      ? builder(null)
      : PressTracker(
          enabled: enabled,
          yieldToInnerControls: true,
          onHighlightChanged: onPress,
          child: builder(onPress),
        );

  @override
  Widget build(BuildContext context) {
    final boxPress = settingsRowPress(context);
    if (boxPress != null) return _tracked(boxPress);
    return PhonePressable(
      pressedGive: ExpressivePressable.defaultPressedGive,
      builder: (context, onPress) => _tracked(onPress),
    );
  }
}

/// A connected row's box, which gives under a press on what is in it.
class _PressableRowBox extends StatelessWidget {
  const _PressableRowBox({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => PhonePressable(
    pressedGive: ExpressivePressable.defaultPressedGive,
    builder: (context, onPress) => onPress == null
        ? child
        : _RowPressScope(onPress: onPress, child: child),
  );
}

/// One row of a connected run that a list builds as it scrolls: its own
/// surface, 2dp under the row before it.
class ConnectedGroupRow extends StatelessWidget {
  const ConnectedGroupRow({
    super.key,
    required this.index,
    required this.count,
    required this.child,
    this.pressable = false,
    this.side = 16,
  });

  final int index;
  final int count;
  final Widget child;

  /// For a custom row with an ink of its own that reports no press: the
  /// box gives under a finger on it ([ConnectedRowPress]).
  final bool pressable;

  /// The margin on either side of the box.
  final double side;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(side, index == 0 ? 4 : 2, side, 0),
    child: _RowSurface(
      first: index == 0,
      last: index == count - 1,
      child: pressable ? ConnectedRowPress(enabled: true, child: child) : child,
    ),
  );
}

class _RowSurface extends StatelessWidget {
  const _RowSurface({
    required this.first,
    required this.last,
    required this.child,
  });

  final bool first;
  final bool last;
  final Widget child;

  @override
  Widget build(BuildContext context) => _PressableRowBox(
    child: ControlSurface(
      color: settingsGroupColor(context),
      onSheet: ControlSurface.maybeOf(context)?.onSheet ?? false,
      child: Material(
        color: settingsGroupColor(context),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: connectedRowRadius(context, first: first, last: last),
        ),
        child: child,
      ),
    ),
  );
}

/// Names a custom row for the search, which cannot read its title.
class SettingsRowLabel extends StatelessWidget {
  const SettingsRowLabel({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// The search label of a standard settings row, or null for a custom one.
String? settingsRowLabel(Widget row) => switch (row) {
  SettingsItem(:final title) => title,
  SettingsSwitchItem(:final title) => title,
  SettingsSegmentedRow(:final title) => title,
  SettingsChoiceItem(:final title) => title,
  SettingsSliderRow(:final title) => title,
  SettingsSearchTarget(:final label) => label,
  SettingsRowLabel(:final label) => label,
  SettingsReveal(:final child) => settingsRowLabel(child),
  KeyedSubtree(:final child) => settingsRowLabel(child),
  SettingsDimmed(:final child) => settingsRowLabel(child),
  SettingsLabelled(:final title) => title,
  _ => null,
};

/// A row of a page's own that a search of Settings can show by its [title].
abstract interface class SettingsLabelled {
  String get title;
}

/// A group's rows, each a surface of its own, 2dp apart. A row the page adds
/// or leaves out, or a [SettingsReveal] that turns, grows or shrinks in its
/// place. In a search of Settings only the rows it found are there.
class ConnectedGroup extends StatelessWidget {
  const ConnectedGroup({
    super.key,
    required this.margin,
    required this.children,
  });

  final EdgeInsetsGeometry margin;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final part = SettingsPartScope.maybeOf(context);
    final only = part?.only;
    // A search that leads to a hidden row shows it.
    final target = SettingsSearchHighlightScope.targetOf(context);
    final rows = <Widget>[];
    for (final row in children) {
      final label = settingsRowLabel(row);
      if (only != null && !only.contains(label)) continue;
      if (row case SettingsReveal(:final visible, :final child)) {
        if (visible || only != null || (label != null && label == target)) {
          rows.add(child);
        }
      } else {
        rows.add(row);
      }
    }
    if (only != null) {
      part?.found?.add([for (final row in rows) ?settingsRowLabel(row)]);
      if (rows.isEmpty) return const SizedBox.shrink();
    }
    return _AnimatedRows(margin: margin, rows: rows);
  }
}

/// Moves [controller] to shown or hidden on the surface spring, which plays
/// at the animation speed setting and jumps with reduced motion.
void moveReveal(
  AnimationController controller,
  BuildContext context,
  bool visible,
) {
  final motion = AppMotion.surface(context);
  if (motion.duration == Duration.zero) {
    controller.value = visible ? 1 : 0;
  } else if (visible) {
    controller.animateTo(1, duration: motion.duration, curve: motion.curve);
  } else {
    // Backwards, so the controller ends dismissed and the row leaves.
    controller.animateBack(0, duration: motion.duration, curve: motion.leaving);
  }
}

class RevealTransition extends StatelessWidget {
  const RevealTransition({
    super.key,
    this.movingKey,
    required this.animation,
    required this.child,
  });

  final GlobalKey? movingKey;
  final AnimationController? animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final animation = this.animation;
    if (animation == null) {
      return TransitionTapGuard(key: movingKey, ignoring: false, child: child);
    }
    // A switch can remove an option while the last row is still in sight.
    final leaving = animation.status == AnimationStatus.reverse;
    return ExcludeFocus(
      excluding: leaving,
      child: AnimatedBuilder(
        animation: animation,
        child: FadeTransition(
          opacity: animation,
          child: TransitionTapGuard(
            key: movingKey,
            ignoring: leaving,
            child: child,
          ),
        ),
        builder: (context, child) => ClipRect(
          clipBehavior: animation.value < 1 ? Clip.hardEdge : Clip.none,
          child: Align(
            alignment: AlignmentDirectional.topStart,
            heightFactor: animation.value,
            child: child,
          ),
        ),
      ),
    );
  }
}

class _AnimatedRows extends StatefulWidget {
  const _AnimatedRows({required this.margin, required this.rows});

  final EdgeInsetsGeometry margin;
  final List<Widget> rows;

  @override
  State<_AnimatedRows> createState() => _AnimatedRowsState();
}

class _MovingRow {
  _MovingRow(this.child);

  /// Keeps the row's state while its place in the group changes.
  final key = GlobalKey();
  Widget child;

  /// Null for a row that never moved or has come in.
  AnimationController? motion;
  bool leaving = false;
}

class _AnimatedRowsState extends State<_AnimatedRows>
    with TickerProviderStateMixin {
  late List<_MovingRow> _rows = [
    for (final child in widget.rows) _MovingRow(child),
  ];

  /// Whether two rows are one: by title, or by mark where the title tells
  /// the state, as an account's name does.
  static bool _same(Widget a, Widget b) =>
      a.runtimeType == b.runtimeType &&
      a.key == b.key &&
      (settingsRowLabel(a) == settingsRowLabel(b) || _sameMark(a, b));

  static bool _sameMark(Widget a, Widget b) => switch ((a, b)) {
    (final SettingsItem a, final SettingsItem b) =>
      (a.icon != null || a.leading != null) &&
          a.icon == b.icon &&
          a.leading.runtimeType == b.leading.runtimeType,
    _ => false,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!MediaQuery.disableAnimationsOf(context)) return;
    for (final row in _rows) {
      final motion = row.motion;
      if (motion != null) motion.value = row.leaving ? 0 : 1;
    }
    _tidy();
  }

  @override
  void didUpdateWidget(_AnimatedRows oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.rows;
    // A usual rebuild has the same rows in the same places.
    if (next.length != _rows.length) return _merge(next);
    for (final (index, row) in _rows.indexed) {
      if (row.leaving || row.child.runtimeType != next[index].runtimeType) {
        return _merge(next);
      }
    }
    for (final (index, row) in _rows.indexed) {
      row.child = next[index];
    }
  }

  /// Puts [next] in place, with the rows it leaves out where they were.
  void _merge(List<Widget> next) {
    final old = _rows;
    // The longest run of rows both lists have, from each pair of places on.
    final run = List.generate(
      old.length + 1,
      (_) => List.filled(next.length + 1, 0),
    );
    for (var i = old.length - 1; i >= 0; i--) {
      for (var j = next.length - 1; j >= 0; j--) {
        run[i][j] = _same(old[i].child, next[j])
            ? run[i + 1][j + 1] + 1
            : max(run[i + 1][j], run[i][j + 1]);
      }
    }
    final rows = <_MovingRow>[];
    var i = 0;
    var j = 0;
    while (i < old.length || j < next.length) {
      if (i < old.length &&
          j < next.length &&
          _same(old[i].child, next[j]) &&
          run[i][j] == run[i + 1][j + 1] + 1) {
        final row = old[i++]..child = next[j++];
        if (row.leaving) _move(row, visible: true);
        rows.add(row);
      } else if (j >= next.length ||
          (i < old.length && run[i + 1][j] >= run[i][j + 1])) {
        final row = old[i++];
        if (!row.leaving) _move(row, visible: false);
        rows.add(row);
      } else {
        final row = _MovingRow(next[j++]);
        _move(row, visible: true);
        rows.add(row);
      }
    }
    _rows = rows;
    _tidy();
  }

  void _move(_MovingRow row, {required bool visible}) {
    row.leaving = !visible;
    final motion = row.motion ??= AnimationController(
      vsync: this,
      value: visible ? 0 : 1,
    )..addStatusListener((_) => _settled(row));
    moveReveal(motion, context, visible);
  }

  void _settled(_MovingRow row) {
    // Without motion the end comes during a build, which tidies by itself.
    if (!mounted || row.motion!.isAnimating) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.transientCallbacks) {
      setState(_tidy);
    }
  }

  void _tidy() {
    for (final row in _rows) {
      final motion = row.motion;
      if (motion == null || motion.isAnimating) continue;
      if (row.leaving || motion.isCompleted) {
        motion.dispose();
        row.motion = null;
      }
    }
    _rows.removeWhere((row) => row.leaving && row.motion == null);
  }

  @override
  void dispose() {
    for (final row in _rows) {
      row.motion?.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_rows.isEmpty) return const SizedBox.shrink();
    final last = _rows.length - 1;
    return Padding(
      padding: widget.margin,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, row) in _rows.indexed) ...[
            if (index > 0) const SizedBox(height: 2),
            KeyedSubtree(
              key: ObjectKey(row),
              child: SettingsRowEntrance.of(
                context,
                _RowSurface(
                  first: index == 0,
                  last: index == last,
                  child: RevealTransition(
                    movingKey: row.key,
                    animation: row.motion,
                    child: row.child,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The trailing mark of a choice row on a page: a check when [selected],
/// else an empty slot, so an unselected choice shows no "opens a page" arrow.
class SettingsChoiceMark extends StatelessWidget {
  const SettingsChoiceMark({
    super.key,
    required this.selected,
    this.icon = Icons.check,
  });

  final bool selected;
  final IconData icon;

  static const _still = AppMotionSpec(Duration.zero, Curves.linear);

  @override
  Widget build(BuildContext context) {
    // The check grows in where it is chosen and fades where it leaves,
    // together, so a pick reads as the check moving.
    final grow = AppMotion.spatialFast(context, _still);
    final fade = AppMotion.effectsFast(context, _still);
    return SizedBox.square(
      dimension: 24,
      child: AnimatedOpacity(
        opacity: selected ? 1 : 0,
        duration: fade.duration,
        curve: fade.curve,
        child: AnimatedScale(
          scale: selected ? 1 : 0.6,
          duration: grow.duration,
          curve: grow.curve,
          child: AppIcon(icon, color: Theme.of(context).colorScheme.primary),
        ),
      ),
    );
  }
}

/// What stands under a row's labels, which opens and closes its room when it
/// comes and goes. A row that never had one carries no animation.
class SettingsRowFooter extends StatefulWidget {
  const SettingsRowFooter(this.footer, {super.key});

  final Widget? footer;

  @override
  State<SettingsRowFooter> createState() => _SettingsRowFooterState();
}

class _SettingsRowFooterState extends State<SettingsRowFooter> {
  bool _used = false;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    _used = _open = widget.footer != null;
  }

  @override
  void didUpdateWidget(SettingsRowFooter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_used || widget.footer == null) return;
    // The fold is there closed for a frame, so it has a room to open.
    _used = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _open = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_used) return const SizedBox.shrink();
    final footer = widget.footer;
    return FoldAway(
      shown: _open && footer != null,
      child: footer == null
          ? const SizedBox.shrink()
          : Padding(padding: const EdgeInsets.only(top: 8), child: footer),
    );
  }
}
