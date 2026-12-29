import 'dart:math' as math;
import 'dart:ui' show BoxHeightStyle, ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../third_party/mornye/lyric_motion.dart';
import 'lyrics.dart';

/// A stretch of a lyric line, as character offsets into its text, and the
/// time during which it lights up.
typedef LyricUnit = ({int start, int end, Duration from, Duration to});

/// How far along a line the fill is: everything before [sungEnd] is lit,
/// [current] is the stretch lighting up and [fraction] how much of it is.
typedef LyricFillState = ({int sungEnd, LyricUnit? current, double fraction});

/// The stretches of [line] that light up one after another.
///
/// When the file times each word, these are those words at those times.
///
/// Most files only say when a line starts. Then the line is divided into its
/// words and the time until [nextLineAt] is shared between them by length.
/// That is an even sweep, not knowledge of when each word is sung, and it is
/// capped so a line followed by a long instrumental gap doesn't crawl.
List<LyricUnit> lyricUnits(LyricLine line, {required Duration? nextLineAt}) {
  final text = line.text;
  final start = line.time;
  if (start == null || text.trim().isEmpty) return const [];

  final words = line.words;
  if (words.isNotEmpty) {
    final units = <LyricUnit>[];
    var cursor = 0;
    for (final (index, word) in words.indexed) {
      final piece = word.text.trim();
      final at = text.indexOf(piece, cursor);
      if (at < 0) continue;
      cursor = at + piece.length;
      final Duration to;
      if (index + 1 < words.length) {
        to = words[index + 1].time;
      } else {
        // The last word ends where the file says, else at the next line,
        // but is never held for longer than a long note.
        final limit = word.time + const Duration(milliseconds: 1500);
        final stated = line.end ?? nextLineAt;
        to = stated != null && stated > word.time && stated < limit
            ? stated
            : limit;
      }
      units.add((start: at, end: cursor, from: word.time, to: to));
    }
    return units;
  }

  // Words, or single characters for a script written without spaces.
  var pieces = [
    for (final match in RegExp(r'\S+').allMatches(text))
      (start: match.start, end: match.end),
  ];
  if (pieces.length == 1 && pieces.single.end - pieces.single.start > 8) {
    final only = pieces.single;
    var at = only.start;
    pieces = [
      for (final character in text.substring(only.start, only.end).characters)
        (start: at, end: at += character.length),
    ];
  }
  if (pieces.isEmpty) return const [];

  final letters = pieces.fold(0, (sum, piece) => sum + piece.end - piece.start);
  // Roughly how long this much text takes to sing, for when the next line is
  // a long way off.
  final estimate = Duration(
    milliseconds: math.max(2000, (320 * pieces.length + 55 * letters) * 3 ~/ 2),
  );
  final gap = nextLineAt == null ? null : nextLineAt - start;
  final window = gap == null || gap <= Duration.zero
      ? estimate
      : (gap * 0.96 < estimate ? gap * 0.96 : estimate);

  // Longer words get more of the time.
  final weights = [for (final piece in pieces) piece.end - piece.start + 1];
  final total = weights.fold(0, (sum, weight) => sum + weight);
  final units = <LyricUnit>[];
  var passed = 0;
  for (final (index, piece) in pieces.indexed) {
    final from = start + window * (passed / total);
    passed += weights[index];
    units.add((
      start: piece.start,
      end: piece.end,
      from: from,
      to: start + window * (passed / total),
    ));
  }
  return units;
}

/// Where the fill of [units] has got to at [position].
LyricFillState lyricFillAt(List<LyricUnit> units, Duration position) {
  var sungEnd = 0;
  for (final unit in units) {
    if (position >= unit.to) {
      sungEnd = unit.end;
      continue;
    }
    if (position < unit.from) break;
    final length = (unit.to - unit.from).inMicroseconds;
    return (
      sungEnd: sungEnd,
      current: unit,
      fraction: length <= 0
          ? 1
          : ((position - unit.from).inMicroseconds / length).clamp(0.0, 1.0),
    );
  }
  return (sungEnd: sungEnd, current: null, fraction: 0);
}

/// The line being sung: its words wait in a dim colour, and light up one
/// after another behind a soft edge that moves across them. A word rises a
/// little as it is sung. It repaints with [position], frame by frame.
///
/// It lays the text out exactly as the [Text] it takes the place of (see
/// [layOut]), so the two coincide however the line wraps and whatever the
/// script.
class LyricFill extends StatefulWidget {
  const LyricFill({
    super.key,
    required this.text,
    required this.style,
    required this.units,
    required this.position,
    this.waiting = 0.4,
    this.lift = 0,
    this.timed = false,
    this.singleLine = false,
  });

  final String text;

  /// The lit style: the line's own style in its full colour.
  final TextStyle style;
  final List<LyricUnit> units;
  final ValueListenable<Duration> position;

  /// How bright the words still to come are, next to the sung ones.
  final double waiting;

  /// How far a word stands above its place once it is sung.
  final double lift;

  /// Whether the file times each word. Only then is it known which words are
  /// held, and those rise further and glow.
  final bool timed;

  /// Keeps the text on one line, however long.
  final bool singleLine;

  /// Lays [text] out the way a [Text] placed at [context] would: in [style]
  /// over the text style of the page around it, for the app's language, with
  /// the same alignment and scale.
  ///
  /// A line is such a [Text] until it is sung, and this has to land on the
  /// same pixels. The language matters: in the app's typeface, text
  /// laid out without it sits about a pixel lower than text laid out for
  /// it, which showed as the line dropping a little when it lit up.
  static TextPainter layOut(
    BuildContext context, {
    required String text,
    required TextStyle style,
    required double maxWidth,
  }) {
    final page = DefaultTextStyle.of(context);
    var resolved = style.inherit ? page.style.merge(style) : style;
    if (MediaQuery.boldTextOf(context)) {
      resolved = resolved.merge(const TextStyle(fontWeight: FontWeight.bold));
    }
    return TextPainter(
      text: TextSpan(text: text, style: resolved),
      textAlign: page.textAlign ?? TextAlign.start,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
      textWidthBasis: page.textWidthBasis,
      textHeightBehavior:
          page.textHeightBehavior ?? DefaultTextHeightBehavior.maybeOf(context),
    )..layout(maxWidth: maxWidth);
  }

  @override
  State<LyricFill> createState() => _LyricFillState();
}

class _LyricFillState extends State<LyricFill> {
  TextPainter? _painter;
  Object? _laidOutFor;

  TextPainter _layout(double maxWidth) {
    // Everything [LyricFill.layOut] reads from the page.
    final page = DefaultTextStyle.of(context);
    final key = (
      widget.text,
      widget.style,
      maxWidth,
      Directionality.of(context),
      MediaQuery.textScalerOf(context),
      MediaQuery.boldTextOf(context),
      Localizations.maybeLocaleOf(context),
      DefaultTextHeightBehavior.maybeOf(context),
      (
        page.style,
        page.textAlign,
        page.textWidthBasis,
        page.textHeightBehavior,
      ),
    );
    final existing = _painter;
    if (existing != null && key == _laidOutFor) return existing;
    existing?.dispose();
    _laidOutFor = key;
    return _painter = LyricFill.layOut(
      context,
      text: widget.text,
      style: widget.style,
      maxWidth: maxWidth,
    );
  }

  @override
  void dispose() {
    _painter?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final painter = _layout(
          widget.singleLine ? double.infinity : box.maxWidth,
        );
        return CustomPaint(
          size: painter.size,
          painter: _FillPainter(
            painter,
            widget.units,
            widget.position,
            waiting: widget.waiting,
            lift: widget.lift,
            timed: widget.timed,
          ),
        );
      },
    );
  }
}

class _FillPainter extends CustomPainter {
  _FillPainter(
    this.text,
    this.units,
    this.position, {
    required this.waiting,
    required this.lift,
    required this.timed,
  }) : super(repaint: position);

  final TextPainter text;
  final List<LyricUnit> units;
  final ValueListenable<Duration> position;
  final double waiting;
  final double lift;
  final bool timed;

  /// Room around the text for glyphs that reach out of their line.
  static const _room = 8.0;

  /// What each unit draws: its word and the space after it, over the whole
  /// height of the line. Together the units cover all of the text.
  late final List<List<Rect>> _areas = [
    for (final (index, unit) in units.indexed)
      [
        for (final box in text.getBoxesForSelection(
          TextSelection(
            baseOffset: index == 0 ? 0 : unit.start,
            extentOffset: index + 1 < units.length
                ? units[index + 1].start
                : text.plainText.length,
          ),
          boxHeightStyle: BoxHeightStyle.max,
        ))
          _reachingOut(box.toRect()),
      ],
  ];

  /// The word alone, for the edge that moves across it.
  late final List<List<TextBox>> _words = [
    for (final unit in units)
      text.getBoxesForSelection(
        TextSelection(baseOffset: unit.start, extentOffset: unit.end),
        boxHeightStyle: BoxHeightStyle.max,
      ),
  ];

  /// The outer edges of the text have nothing beside them to run into.
  Rect _reachingOut(Rect box) => Rect.fromLTRB(
    box.left <= 0.5 ? box.left - _room : box.left,
    box.top <= 0.5 ? box.top - _room : box.top,
    box.right >= text.width - 0.5 ? box.right + _room : box.right,
    box.bottom >= text.height - 0.5 ? box.bottom + _room : box.bottom,
  );

  /// Draws the text inside [area], raised by [by].
  void _draw(Canvas canvas, Path area, double by) {
    canvas
      ..save()
      ..translate(0, -by)
      ..clipPath(area, doAntiAlias: false);
    text.paint(canvas, Offset.zero);
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final now = position.value;
    final fill = lyricFillAt(units, now);
    final all = (Offset.zero & size).inflate(_room + 2 * lift);

    // By how far they are raised, in steps too fine to see: words at the
    // same height share a draw.
    final toCome = <double, Path>{};
    final sung = <double, Path>{};
    var raisedNow = 0.0;
    for (final (index, unit) in units.indexed) {
      final raised = lift == 0
          ? 0.0
          : (lift *
                        lyricWordLift(
                          position: now,
                          start: unit.from,
                          end: unit.to,
                          held: timed,
                        ) *
                        4)
                    .round() /
                4;
      final isSung = unit.end <= fill.sungEnd;
      final group = (isSung ? sung : toCome).putIfAbsent(raised, Path.new);
      _areas[index].forEach(group.addRect);
      if (unit == fill.current) raisedNow = raised;
    }

    if (units.isEmpty || toCome.isNotEmpty) {
      // Drawn solid and dimmed as a whole: dimmed through its colour,
      // letters that overlap, as Devanagari ones do along their top line,
      // would show lighter seams where they cross.
      canvas.saveLayer(all, Paint()..color = Color.fromRGBO(0, 0, 0, waiting));
      if (units.isEmpty) text.paint(canvas, Offset.zero);
      toCome.forEach((by, area) => _draw(canvas, area, by));
      canvas.restore();
    }
    if (timed && lift > 0) _paintGlow(canvas, now, fill);
    sung.forEach((by, area) => _draw(canvas, area, by));
    _paintEdge(canvas, fill, raisedNow);
  }

  /// The word being sung, up to the edge that moves across it.
  void _paintEdge(Canvas canvas, LyricFillState fill, double by) {
    final current = fill.current;
    if (current == null || fill.fraction <= 0) return;
    final boxes = _words[units.indexOf(current)];
    final width = boxes.fold(0.0, (sum, box) => sum + box.right - box.left);
    // A wide, soft edge reads as a smooth flow, not a wipe.
    final feather = (width * 0.3).clamp(4.0, 16.0);
    // The edge starts just before the word and ends just past it, so the
    // word is fully lit exactly when its time is up.
    var lit = fill.fraction * (width + feather);
    canvas
      ..save()
      ..translate(0, -by);
    for (final box in boxes) {
      final rect = box.toRect();
      final reach = math.min(lit, rect.width + feather);
      lit -= rect.width;
      if (reach <= 0) break;
      final layer = _reachingOut(rect);
      final leftToRight = box.direction == TextDirection.ltr;
      // Fully lit up to `edge - feather`, fading out to nothing at `edge`.
      final edge = leftToRight ? rect.left + reach : rect.right - reach;
      final solid = leftToRight ? edge - feather : edge + feather;
      canvas
        ..save()
        ..clipRect(layer)
        ..saveLayer(layer, Paint());
      text.paint(canvas, Offset.zero);
      canvas
        ..drawRect(
          layer.inflate(1),
          Paint()
            ..blendMode = BlendMode.dstIn
            ..shader =
                LinearGradient(
                  begin: leftToRight
                      ? Alignment.centerLeft
                      : Alignment.centerRight,
                  end: leftToRight
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  colors: const [Color(0xFFFFFFFF), Color(0x00FFFFFF)],
                ).createShader(
                  leftToRight
                      ? Rect.fromLTRB(solid, layer.top, edge, layer.bottom)
                      : Rect.fromLTRB(edge, layer.top, solid, layer.bottom),
                ),
        )
        ..restore()
        ..restore();
    }
    canvas.restore();
  }

  /// A blurred copy of a held word behind it, as far as it has been sung.
  void _paintGlow(Canvas canvas, Duration now, LyricFillState fill) {
    for (final (index, unit) in units.indexed) {
      final glow = lyricWordGlow(position: now, start: unit.from, end: unit.to);
      if (glow < 0.01) continue;
      final share = unit == fill.current ? fill.fraction : 1.0;
      final area = Path();
      for (final box in _words[index]) {
        final rect = box.toRect();
        final reach = rect.width * share;
        area.addRect(
          box.direction == TextDirection.ltr
              ? Rect.fromLTWH(rect.left, rect.top, reach, rect.height)
              : Rect.fromLTWH(rect.right - reach, rect.top, reach, rect.height),
        );
      }
      final sigma = text.preferredLineHeight * 0.14;
      canvas.saveLayer(
        area.getBounds().inflate(sigma * 3),
        Paint()
          ..color = Color.fromRGBO(0, 0, 0, 0.55 * glow)
          ..imageFilter = ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
      );
      _draw(canvas, area, lift);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_FillPainter old) =>
      old.text != text ||
      old.units != units ||
      old.position != position ||
      old.waiting != waiting ||
      old.lift != lift ||
      old.timed != timed;
}
