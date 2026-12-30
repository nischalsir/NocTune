// From Mornye (lib/screens/onboarding/steps/language_step.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// the languages NocTune speaks.

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';

import '../../../core/language.dart';
import '../../../core/tr.dart';
import 'onboarding_motion.dart';
import 'onboarding_shapes.dart';
import 'onboarding_stage.dart';
import 'onboarding_step.dart';

/// Turning the wheel turns three gears that mesh, and the words of the page
/// change language with it.
class LanguageStep extends OnboardingStep {
  LanguageStep(super.host) {
    _picked = _shown = inUse(host);
    _wheel.jump(_shown.toDouble());
  }

  /// The place in [_languages] of the one the app shows now.
  static int inUse(OnboardingHost host) => math.max(
    0,
    _languages.indexWhere(
      (language) => language.code == resolveLanguage(host.setup.locale),
    ),
  );

  static const _languages = [
    (code: 'en', name: 'English', hello: 'Hello'),
    (code: 'es', name: 'Español', hello: '¡Hola!'),
    (code: 'pt', name: 'Português', hello: 'Olá'),
    (code: 'ru', name: 'Русский', hello: 'Привет'),
    (code: 'ar', name: 'العربية', hello: 'مرحبا'),
    (code: 'hi', name: 'हिन्दी', hello: 'नमस्ते'),
    (code: 'ne', name: 'नेपाली', hello: 'नमस्कार'),
  ];

  static const _ink = Color(0xFF07302F);
  static const _rowHeight = 58.0;
  static const _wheelTop = 236.0;
  static const _wheelMiddle = 134.0;

  /// Teeth, direction from the big gear in degrees, colour and language.
  static const _gears = [
    (teeth: 7, at: -106.0, color: Color(0xFF8AD3CE), code: 'pt'),
    (teeth: 5, at: 64.0, color: Color(0xFFFFD05C), code: 'es'),
  ];
  static const _bigTeeth = 9;
  static const _pitch = 12.0;

  /// Gears of one [pitch] and [tooth] height mesh.
  static SoftRadii gear(int teeth, double pitch, double tooth) {
    final radius = teeth * pitch;
    final depth = math.min(.17, tooth / radius);
    return SoftRadii([
      for (var i = 0; i < 96; i++)
        1 -
            depth +
            depth * math.cos(teeth * i / 96 * math.pi * 2) +
            tooth / radius * .5,
    ]);
  }

  static final _bigGear = gear(_bigTeeth, _pitch, 8.2);
  static final _smallGears = [
    for (final small in _gears) gear(small.teeth, _pitch, 8.2),
  ];

  final _wheel = StageSpring(0, stiffness: 210, damping: .82);
  final _labelIn = [
    for (final _ in _gears) StageSpring(1, stiffness: 170, damping: .6),
  ];
  final _labels = List.filled(_gears.length, '');

  /// The language in use, and the one the wheel shows at the moment.
  int _picked = 0;
  int _shown = 0;
  double _shownAt = -9;
  bool _touched = false;
  bool _held = false;
  double _heldFrom = 0;
  double _heldAt = 0;

  static const _title = 'Choose your language';
  static const _message = 'You can change it later in Settings.';

  String _say(String english) => trIn(_languages[_shown].code, english);

  @override
  OnboardingPage get page => OnboardingPage.language;
  @override
  Color get background => const Color(0xFFB9E9E6);
  @override
  Color get ink => _ink;
  @override
  (Color, Color) get echo => (const Color(0xFFFFD05C), const Color(0xFF7CC8C3));
  @override
  String get title => _say(_title);
  @override
  String get message => _say(_message);
  @override
  String get action => _say('Next');

  /// The tallest words of all languages, so the wheel never moves with them.
  @override
  double get wordsHeight => words.tallestOf(
    _languages.map(
      (language) =>
          (trIn(language.code, _title), trIn(language.code, _message)),
    ),
    wordsWidth,
  );

  /// The words start over whenever the language changes.
  @override
  double get wordsTime => math.min(time - .04, stage.now - _shownAt);

  @override
  void enter() {
    _wheel.jump(_picked.toDouble());
    _show(_picked, quiet: true);
    _shownAt = -9;
  }

  @override
  void update() {
    if (!_touched && !stage.still && !stage.isRead) {
      // A look at the next three languages and back, until a touch.
      final turn = ((time - 1.1) / 1.15).floor();
      const walk = [1, 2, 3, 0];
      final way = _picked + 3 < _languages.length ? 1 : -1;
      if (turn >= 0) {
        _wheel.target = (_picked + walk[math.min(3, turn)] * way).toDouble();
      }
      if (turn > 3) _touched = true;
    }
    if (!_held) _wheel.step(stage.frame);
    _show(_wheel.value.round().clamp(0, _languages.length - 1));
    for (final spring in _labelIn) {
      spring.step(stage.frame);
    }
    if (_touched &&
        !_held &&
        _shown != _picked &&
        (_wheel.value - _shown).abs() < .02 &&
        _wheel.velocity.abs() < .3) {
      _pick(_shown);
    }
  }

  void _show(int index, {bool quiet = false}) {
    if (index == _shown) return;
    _shown = index;
    _shownAt = stage.now;
    if (!quiet && _touched) HapticFeedback.selectionClick();
    host.refresh();
  }

  void _pick(int index) {
    _picked = index;
    host.setup.chooseLocale(_languages[index].code);
  }

  /// A wheel that still turns picks where it is going.
  @override
  void leave() {
    final aimed = _wheel.target.round().clamp(0, _languages.length - 1);
    if (_touched && aimed != _picked) _pick(aimed);
  }

  void _aim(int index) {
    _touched = true;
    _wheel.target = index.clamp(0, _languages.length - 1).toDouble();
  }

  void _dragStart(DragStartDetails details) {
    _touched = _held = true;
    _heldFrom = _wheel.value;
    _heldAt = details.localPosition.dy;
  }

  void _dragUpdate(DragUpdateDetails details) {
    final moved = (_heldAt - details.localPosition.dy) / _rowHeight;
    _wheel.jump((_heldFrom + moved).clamp(-.4, _languages.length - .6));
  }

  void _dragEnd(double velocity) {
    _held = false;
    final rows = -velocity / _rowHeight;
    _aim((_wheel.value + rows * .16).round());
    _wheel.velocity = rows.clamp(-24, 24).toDouble();
  }

  @override
  void paintShapes(ShapeBrush brush) {
    final drift = stage.still ? 0.0 : time * .06;
    final turn = _wheel.value * math.pi * 2 / 9 * 1.5 + drift;
    for (final (i, gear) in _gears.indexed) {
      final angle = gear.at * math.pi / 180;
      final distance = (_bigTeeth + gear.teeth) * _pitch + 1.5;
      final x = 206 + distance * math.sin(angle);
      final y = 114 - distance * math.cos(angle);
      final come = stage.rise(time, after: .14 + i * .1, stiffness: 150);
      brush.fill(
        gear.color,
        _smallGears[i],
        frame.x(x),
        frame.y(y),
        gear.teeth * _pitch * come * frame.scale,
        angle +
            math.pi -
            math.pi / gear.teeth +
            _bigTeeth * (angle - turn) / gear.teeth,
      );
      final shown = _languages[_shown];
      final hello = _languages
          .firstWhere(
            (language) =>
                language.code == (gear.code == shown.code ? 'en' : gear.code),
          )
          .hello;
      if (_labels[i] != hello) {
        _labels[i] = hello;
        _labelIn[i]
          ..value = .3
          ..target = 1;
      }
      _label(brush.canvas, hello, x, y, gear.teeth, come * _labelIn[i].value);
    }
    brush.fill(
      _ink,
      _bigGear,
      frame.x(206),
      frame.y(114),
      _bigTeeth *
          _pitch *
          stage.rise(time, after: .02, stiffness: 150) *
          frame.scale,
      turn,
    );
  }

  /// Keeps the word of a gear at the edge inside the picture.
  void _label(
    Canvas canvas,
    String hello,
    double x,
    double y,
    int teeth,
    double size,
  ) {
    if (size <= .01) return;
    final painter = stage.text(
      hello,
      size: math.min(24, teeth * 3.6),
      color: _ink,
      weight: FontWeight.w700,
    );
    final room = painter.width / 2 + 12;
    canvas
      ..save()
      ..translate(frame.x(x.clamp(room, 412 - room)), frame.y(y))
      ..scale(size * frame.scale);
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
    canvas.restore();
  }

  @override
  void paintScene(ShapeBrush brush) {
    final canvas = brush.canvas;
    _paintHello(
      canvas,
      _languages[_shown].hello,
      const Offset(206, 114),
      since: math.min(time - .15, stage.now - _shownAt),
    );
    final come = stage.rise(time, after: .3, stiffness: 190, damping: .7);
    final opacity = (come * 2).clamp(0.0, 1.0);
    final top = _wheelTop + _wheelMiddle + (1 - come) * 90;
    brush.box(
      Rect.fromCenter(center: Offset(206, top), width: 332, height: 62),
      31,
      const Color(0xFF86CDC9).withValues(alpha: opacity),
    );
    for (final (i, language) in _languages.indexed) {
      final away = i - _wheel.value;
      final distance = away.abs();
      final shown = opacity * (1.14 - distance * .47).clamp(0.0, 1.0);
      if (shown <= .01) continue;
      final painter = stage.text(
        language.name,
        size: 27,
        color: _ink.withValues(alpha: (shown * 40).round() / 40),
        weight: FontWeight.w700,
        tracking: -.015,
      );
      final y = top + away * _rowHeight + (1 - come) * distance * 40;
      canvas
        ..save()
        ..translate(206, y)
        ..scale(mix(.74, 1, (1 - distance).clamp(0.0, 1.0)));
      painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
      canvas.restore();
    }
  }

  /// The greeting in the middle of the big gear, letter by letter.
  void _paintHello(
    Canvas canvas,
    String hello,
    Offset at, {
    required double since,
    double scale = 1,
  }) {
    // Letters that join up come in as one.
    final joined = hello.runes.any((rune) => rune > 0x600 && rune < 0x980);
    final letters = joined ? [hello] : hello.characters.toList();
    final size =
        scale *
        (hello.characters.length > (joined ? 3 : 6)
            ? 37.0
            : hello.characters.length > 4
            ? 45.0
            : 56.0);
    TextPainter lay(String text) => stage.text(
      text,
      size: size,
      color: const Color(0xFFC9F5F1),
      weight: FontWeight.w700,
      tracking: -.03,
    );
    final whole = lay(hello);
    var offset = 0;
    for (final (i, letter) in letters.indexed) {
      final x = joined
          ? 0.0
          : whole.getOffsetForCaret(TextPosition(offset: offset), Rect.zero).dx;
      offset += letter.length;
      final come = stage.rise(
        since,
        after: i * .035,
        stiffness: 340,
        damping: .55,
      );
      if (come <= .02) continue;
      final painter = lay(letter);
      canvas
        ..save()
        ..translate(
          at.dx - whole.width / 2 + x + painter.width / 2,
          at.dy + (1 - come) * 26 * scale,
        )
        ..rotate((1 - come) * 16 * math.pi / 180)
        ..scale(come.clamp(0.0, 1.0));
      painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
      canvas.restore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final last = _languages.length - 1;
    return StagePoses(
      step: this,
      sizes: const [Size(412, 330)],
      place: (put) => put(0, 206, _wheelTop + 165),
      children: [
        Semantics(
          container: true,
          label: tr('Choose Language'),
          value: _languages[_shown].name,
          increasedValue: _languages[math.min(last, _shown + 1)].name,
          decreasedValue: _languages[math.max(0, _shown - 1)].name,
          onIncrease: () => _aim(_shown + 1),
          onDecrease: () => _aim(_shown - 1),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            excludeFromSemantics: true,
            onTapUp: (details) => _aim(
              _wheel.value.round() +
                  ((details.localPosition.dy - _wheelMiddle) / _rowHeight)
                      .round(),
            ),
            onVerticalDragStart: _dragStart,
            onVerticalDragUpdate: _dragUpdate,
            onVerticalDragEnd: (details) =>
                _dragEnd(details.velocity.pixelsPerSecond.dy),
            onVerticalDragCancel: () => _held = false,
          ),
        ),
      ],
    );
  }

  @override
  Path entrance(double f) {
    final path = Path();
    final rush = OnboardingStep.rush(f);
    final right = stage.width;
    final height = stage.height;
    OnboardingStep.grow(
      path,
      SoftShape.cookie9,
      right + mix(78, -92, f),
      height * .56,
      mix(16, 1040 * reach, rush),
      -f * 1.5,
    );
    OnboardingStep.grow(
      path,
      SoftShape.cookie6,
      right + 44,
      height * .15,
      mix(-40, 660 * reach, rush),
      f * 2,
    );
    OnboardingStep.grow(
      path,
      SoftShape.cookie7,
      right + 44,
      height * .96,
      mix(-70, 660 * reach, rush),
      f * 1.8,
    );
    return path;
  }
}
