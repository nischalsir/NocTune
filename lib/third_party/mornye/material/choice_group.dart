// From Mornye (lib/widgets/app_choice_chip.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// only the group its choices share.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import 'material_layer.dart';

const _still = AppMotionSpec(Duration.zero, Curves.linear);

/// A member's part in the selection travelling in an [AppChoiceChipGroup].
enum AppChoiceGroupRole {
  /// At rest, or only passed over: it shows its own fill.
  own,

  /// The travelling fill sets out from it: its own fill shows unchosen.
  leaving,

  /// The travelling fill is on its way to it: it holds its own fill until
  /// the fill arrives, then takes it over unseen.
  arriving,
}

/// Lets a single-choice control join an [AppChoiceChipGroup] as
/// the others do, so one travel serves every kind of choice.
///
/// The state reports [choiceSelected], rebuilds with [choiceGroup], wraps
/// its drawn pill (inside its press give, under its label) in
/// [choiceGroupPill], and sets its own fill by [choiceGroupRole]; a label
/// takes the chosen colour by [choiceGroupCoverage].
mixin AppChoiceGroupMember<T extends StatefulWidget> on State<T> {
  final _entry = _ChipEntry();
  _ChipGroup? _group;
  AppChoiceGroupRole _role = AppChoiceGroupRole.own;
  bool _reported = false;

  /// Whether the control is chosen.
  bool get choiceSelected;

  /// The group to rebuild with while its fill travels; null outside one.
  Listenable? get choiceGroup => _group;

  /// Whether a fill is travelling in the group now.
  bool get choiceGroupTravelling => _group?.travelling ?? false;

  AppChoiceGroupRole get choiceGroupRole => _role;

  /// How much of the control's width the travelling fill covers, 0 to 1.
  double get choiceGroupCoverage => _group?.coverage(_entry) ?? 0;

  /// Whether a change of [choiceSelected] since [oldWidget] sets the fill
  /// travelling; false where the control already shows its new state, such
  /// as a pill that followed a swipe.
  @protected
  bool choiceTravels(covariant T oldWidget) => true;

  /// Called after the group joins or leaves, or [choiceGroupRole] changes.
  @protected
  void didChangeChoiceGroup(AppChoiceGroupRole previous) {}

  /// [child], the control's drawn pill, with the control's share of the
  /// travelling fill painted under it in [travelling]; [fill], the
  /// control's own fill, is painted first in [shape] (a stadium when null)
  /// unless transparent.
  @protected
  Widget choiceGroupPill({
    required Color fill,
    required Color travelling,
    required Widget child,
    ShapeBorder? shape,
  }) {
    final group = _group;
    if (group == null) return child;
    return _GroupPill(
      entry: _entry,
      group: group,
      fill: fill,
      travelling: travelling,
      shape: shape,
      child: child,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final group = _ChipGroupScope.maybeOf(context);
    if (identical(group, _group)) return;
    _group?.removeListener(_onGroup);
    _group?.remove(_entry);
    _group = group;
    final previous = _role;
    _role = AppChoiceGroupRole.own;
    _reported = choiceSelected;
    group?.add(_entry, selected: _reported);
    group?.addListener(_onGroup);
    didChangeChoiceGroup(previous);
  }

  @override
  void didUpdateWidget(covariant T oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selected = choiceSelected;
    if (selected == _reported) return;
    _reported = selected;
    _group?.changed(
      _entry,
      selected: selected,
      travel: choiceTravels(oldWidget),
      lead: AppMotion.surface(context),
      trail: AppMotion.spatial(context, _still),
    );
  }

  @override
  void dispose() {
    _group?.removeListener(_onGroup);
    _group?.remove(_entry);
    super.dispose();
  }

  void _onGroup() {
    final group = _group!;
    final role = group.leaving(_entry)
        ? AppChoiceGroupRole.leaving
        : group.arriving(_entry)
        ? AppChoiceGroupRole.arriving
        : AppChoiceGroupRole.own;
    if (role == _role) return;
    final previous = _role;
    _role = role;
    didChangeChoiceGroup(previous);
  }
}

/// Lets the selection travel between the single-choice choices in
/// [child], as the bottom bar's pill does: one chosen fill moves from the
/// old chip to the new one, stretching on its way, and each label crosses
/// as it passes. Between chips on different lines of a wrap, and under
/// reduced motion, the chips cross-fade in place as they do alone; Mornye
/// and TV are unchanged.
///
/// Put it directly around the `Wrap` or `Row` that holds the chips, inside
/// any scroll view. Chips that toggle on their own (filters) need no group.
/// Other single-choice pills join through [AppChoiceGroupMember].
class AppChoiceChipGroup extends StatefulWidget {
  const AppChoiceChipGroup({super.key, required this.child});

  final Widget child;

  @override
  State<AppChoiceChipGroup> createState() => _AppChoiceChipGroupState();
}

class _AppChoiceChipGroupState extends State<AppChoiceChipGroup>
    with SingleTickerProviderStateMixin {
  late final _group = _ChipGroup(this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _group._end();
  }

  @override
  void dispose() {
    _group.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ChipGroupScope(
    group: _group,
    child: _ChipGroupBox(group: _group, child: widget.child),
  );
}

class _ChipGroupScope extends InheritedWidget {
  const _ChipGroupScope({required this.group, required super.child});

  final _ChipGroup group;

  static _ChipGroup? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ChipGroupScope>()?.group;

  @override
  bool updateShouldNotify(_ChipGroupScope oldWidget) =>
      !identical(group, oldWidget.group);
}

/// The space a group measures its chips in.
class _ChipGroupBox extends SingleChildRenderObjectWidget {
  const _ChipGroupBox({required this.group, super.child});

  final _ChipGroup group;

  @override
  _RenderChipGroupBox createRenderObject(BuildContext context) =>
      _RenderChipGroupBox(group);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderChipGroupBox renderObject,
  ) {
    renderObject.group = group;
  }
}

class _RenderChipGroupBox extends RenderProxyBox {
  _RenderChipGroupBox(this.group);

  _ChipGroup group;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    group.box = this;
  }

  @override
  void detach() {
    if (identical(group.box, this)) group.box = null;
    super.detach();
  }
}

/// One chip of an [AppChoiceChipGroup], found through its pill.
class _ChipEntry {
  _RenderGroupPill? pill;

  /// The chip's drawn pill in [box]'s space, its press included.
  Rect? rectIn(RenderBox? box) {
    final pill = this.pill;
    final chip = pill?.child;
    if (box == null ||
        pill == null ||
        chip == null ||
        !box.attached ||
        !pill.attached ||
        !chip.hasSize) {
      return null;
    }
    return MatrixUtils.transformRect(
      pill.getTransformTo(box),
      Offset.zero & chip.size,
    );
  }
}

/// Whether [a] and [b] sit on one line of a wrap.
bool _sameLine(Rect a, Rect b) =>
    math.min(a.bottom, b.bottom) - math.max(a.top, b.top) >
    math.min(a.height, b.height) / 2;

/// The chips of a group and the chosen fill travelling between them.
class _ChipGroup extends ChangeNotifier {
  _ChipGroup(this._vsync);

  final TickerProvider _vsync;
  RenderBox? box;
  final _entries = <_ChipEntry>{};

  /// The chosen chip, at rest or with the fill on its way to it.
  _ChipEntry? _chosen;

  /// The chip the fill left and where it set out, while it travels.
  _ChipEntry? _from;
  Rect? _fromRect;
  bool _rightward = true;
  Ticker? _ticker;
  Duration _total = Duration.zero;
  double _progress = 0;
  Curve _lead = Curves.linear;
  Curve _trail = Curves.linear;

  // One build's selection changes, settled once that build has run.
  _ChipEntry? _gained;
  _ChipEntry? _lost;
  AppMotionSpec _leadSpec = _still;
  AppMotionSpec _trailSpec = _still;
  bool _pending = false;

  /// Where a fill already on its way was when the change came.
  Rect? _setOut;

  /// Whether a member already shows the change, so nothing travels.
  bool _stays = false;

  /// The frame the change was built in, so the fill moves on the frame
  /// after it, as the bottom bar's pill does.
  Duration? _changedAt;

  void add(_ChipEntry entry, {required bool selected}) {
    _entries.add(entry);
    if (selected) _chosen ??= entry;
  }

  void remove(_ChipEntry entry) {
    _entries.remove(entry);
    if (identical(_gained, entry)) _gained = null;
    if (identical(_lost, entry)) _lost = null;
    if (identical(_chosen, entry) || identical(_from, entry)) {
      if (identical(_chosen, entry)) _chosen = null;
      // Not while the tree is being taken down.
      scheduleMicrotask(_end);
    }
  }

  void changed(
    _ChipEntry entry, {
    required bool selected,
    required bool travel,
    required AppMotionSpec lead,
    required AppMotionSpec trail,
  }) {
    if (selected) {
      _gained = entry;
    } else {
      _lost = entry;
    }
    _leadSpec = lead;
    _trailSpec = trail;
    if (_pending) {
      _stays |= !travel;
      return;
    }
    _pending = true;
    _stays = !travel;
    // Mid-way, the fill sets out again from where it is.
    _setOut = indicator;
    final scheduler = SchedulerBinding.instance;
    _changedAt = scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks
        ? scheduler.currentFrameTimeStamp
        : null;
    scheduleMicrotask(_settle);
  }

  void _settle() {
    _pending = false;
    if (_disposed) return;
    final gained = _gained;
    final lost = _lost;
    final setOut = _setOut;
    _gained = _lost = null;
    _setOut = null;
    if (gained == null) {
      if (identical(lost, _chosen)) _chosen = null;
      _end();
      return;
    }
    final from = setOut ?? lost?.rectIn(box);
    _chosen = gained;
    final to = gained.rectIn(box);
    final total = _leadSpec.duration > _trailSpec.duration
        ? _leadSpec.duration
        : _trailSpec.duration;
    if (_stays ||
        lost == null ||
        from == null ||
        to == null ||
        total == Duration.zero ||
        !_sameLine(from, to)) {
      _end();
      return;
    }
    double part(Duration duration) =>
        duration.inMicroseconds / total.inMicroseconds;
    _from = lost;
    _fromRect = from;
    _rightward = to.center.dx >= from.center.dx;
    _lead = Interval(0, part(_leadSpec.duration), curve: _leadSpec.curve);
    _trail = Interval(0, part(_trailSpec.duration), curve: _trailSpec.curve);
    _total = total;
    _progress = 0;
    final ticker = _ticker ??= _vsync.createTicker(_tick);
    ticker
      ..stop()
      ..start();
    notifyListeners();
  }

  void _tick(Duration elapsed) {
    final changedAt = _changedAt;
    final run = changedAt == null
        ? elapsed
        : SchedulerBinding.instance.currentFrameTimeStamp - changedAt;
    _progress = (run.inMicroseconds / _total.inMicroseconds).clamp(0.0, 1.0);
    if (_progress >= 1) {
      _end();
    } else {
      notifyListeners();
    }
  }

  void _end() {
    // A group taken down mid-travel still has this queued.
    if (_disposed) return;
    _ticker?.stop();
    if (_from == null) return;
    _from = null;
    _fromRect = null;
    notifyListeners();
  }

  bool get travelling => _from != null;

  bool leaving(_ChipEntry entry) => _from != null && identical(_from, entry);

  bool arriving(_ChipEntry entry) => _from != null && identical(_chosen, entry);

  /// The travelling fill in [box]'s space; null at rest. Its leading edge
  /// moves on the surface spring and its trailing edge on the spatial one,
  /// as the bottom bar's pill does.
  Rect? get indicator {
    final from = _fromRect;
    if (_from == null || from == null) return null;
    final to = _chosen?.rectIn(box);
    if (to == null) return null;
    final lead = _lead.transform(_progress);
    final trail = _trail.transform(_progress);
    return Rect.fromLTRB(
      ui.lerpDouble(from.left, to.left, _rightward ? trail : lead)!,
      ui.lerpDouble(from.top, to.top, lead)!,
      ui.lerpDouble(from.right, to.right, _rightward ? lead : trail)!,
      ui.lerpDouble(from.bottom, to.bottom, lead)!,
    );
  }

  /// How much of [entry]'s width the travelling fill covers.
  double coverage(_ChipEntry entry) {
    final fill = indicator;
    if (fill == null) return 0;
    final own = entry.rectIn(box);
    if (own == null || own.width <= 0 || !_sameLine(own, fill)) return 0;
    final overlap =
        math.min(own.right, fill.right) - math.max(own.left, fill.left);
    return (overlap / own.width).clamp(0.0, 1.0);
  }

  // The pills paint in separate repaint boundaries. Measure their current
  // transforms once, after layout, and share them only for this paint pass.
  ({Rect fill, Map<_ChipEntry, Rect?> rects})? _painting;

  /// [entry]'s share of its line: its pill widened halfway to each
  /// neighbour, so each part of the travelling fill is drawn under the chip
  /// it passes. Neighbours overlap by a hair in the gap, so no seam shows.
  ({Rect fill, Rect cell})? shareOf(_ChipEntry entry) {
    if (!travelling) return null;
    var painting = _painting;
    if (painting == null) {
      final fill = indicator;
      if (fill == null) return null;
      painting = _painting = (
        fill: fill,
        rects: {for (final chip in _entries) chip: chip.rectIn(box)},
      );
      scheduleMicrotask(() => _painting = null);
    }
    final own = painting.rects[entry];
    if (own == null) return null;
    var left = own.left - 1e4;
    var right = own.right + 1e4;
    var top = own.top;
    var bottom = own.bottom;
    for (final rect in painting.rects.values) {
      if (rect == null || identical(rect, own) || !_sameLine(own, rect)) {
        continue;
      }
      top = math.min(top, rect.top);
      bottom = math.max(bottom, rect.bottom);
      if (rect.center.dx < own.center.dx) {
        left = math.max(left, (rect.right + own.left) / 2 - 0.5);
      } else {
        right = math.min(right, (own.right + rect.left) / 2 + 0.5);
      }
    }
    final cell = Rect.fromLTRB(left, top, right, bottom);
    return cell.overlaps(painting.fill)
        ? (fill: painting.fill, cell: cell)
        : null;
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _ticker?.dispose();
    super.dispose();
  }
}

/// Paints a grouped chip's own fill, and its share of the travelling fill,
/// under the chip, which draws no fill of its own. The chip is laid out at
/// its own width, as the package chip draws itself, so the fill fits it.
class _GroupPill extends SingleChildRenderObjectWidget {
  const _GroupPill({
    required this.entry,
    required this.group,
    required this.fill,
    required this.travelling,
    this.shape,
    super.child,
  });

  final _ChipEntry entry;
  final _ChipGroup group;
  final Color fill;
  final Color travelling;

  /// The own fill's shape; null draws a stadium.
  final ShapeBorder? shape;

  @override
  _RenderGroupPill createRenderObject(BuildContext context) =>
      _RenderGroupPill(entry, group, fill, travelling, shape);

  @override
  void updateRenderObject(BuildContext context, _RenderGroupPill renderObject) {
    renderObject
      ..entry = entry
      ..group = group
      ..fill = fill
      ..travelling = travelling
      ..shape = shape;
  }
}

class _RenderGroupPill extends RenderProxyBox {
  _RenderGroupPill(
    this._entry,
    this._group,
    this._fill,
    this._travelling,
    this._shape,
  );

  ShapeBorder? _shape;
  set shape(ShapeBorder? value) {
    if (value == _shape) return;
    _shape = value;
    markNeedsPaint();
  }

  _ChipEntry _entry;
  set entry(_ChipEntry value) {
    if (identical(value, _entry)) return;
    if (identical(_entry.pill, this)) _entry.pill = null;
    _entry = value;
    if (attached) value.pill = this;
  }

  _ChipGroup _group;
  set group(_ChipGroup value) {
    if (identical(value, _group)) return;
    if (attached) {
      _group.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _group = value;
    markNeedsPaint();
  }

  Color _fill;
  set fill(Color value) {
    if (value == _fill) return;
    _fill = value;
    markNeedsPaint();
  }

  Color _travelling;
  set travelling(Color value) {
    if (value == _travelling) return;
    _travelling = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _entry.pill = this;
    _group.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    if (identical(_entry.pill, this)) _entry.pill = null;
    _group.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    return constraints.constrain(child.getDryLayout(constraints.loosen()));
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(constraints.loosen(), parentUsesSize: true);
    size = constraints.constrain(child.size);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    final canvas = context.canvas;
    final pill = offset & child.size;
    final shape = _shape;
    if (_fill.a > 0 && shape != null) {
      canvas.drawPath(shape.getOuterPath(pill), Paint()..color = _fill);
    } else if (_fill.a > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(pill, Radius.circular(pill.shortestSide / 2)),
        Paint()..color = _fill,
      );
    }
    final box = _group.box;
    final share = _group.shareOf(_entry);
    if (share != null && box != null) {
      final toLocal = Matrix4.tryInvert(getTransformTo(box));
      if (toLocal != null) {
        // Drawn in the group's space, so the fill is one shape across
        // chips whatever each chip's press.
        canvas
          ..save()
          ..translate(offset.dx, offset.dy)
          ..transform(toLocal.storage)
          ..clipRect(share.cell)
          ..drawRRect(
            RRect.fromRectAndRadius(
              share.fill,
              Radius.circular(share.fill.shortestSide / 2),
            ),
            Paint()..color = _travelling,
          )
          ..restore();
      }
    }
    context.paintChild(child, offset);
  }
}
