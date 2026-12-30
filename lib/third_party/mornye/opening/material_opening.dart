// From Mornye (lib/widgets/opening/app_opening.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own icon, for phones and tablets.

part of 'app_opening.dart';

/// The state of the Material look's opening at one moment.
class _MaterialOpening extends _Opening {
  _MaterialOpening({
    required super.markHeight,
    required super.icon,
    required this.scheme,
  }) : super(quiet: false);

  ColorScheme scheme;

  /// Where the covers circle until Home has them too.
  @override
  double get _circle => 0.34;

  /// Which cover lies on which: the largest at the bottom.
  List<int> _stacked = const [];
  OpeningLanding? landing;

  @override
  double get _end => _bare ? 1.3 : 1.5;

  /// Lets the kept covers come out while the page gets ready.
  @override
  void begin() {
    if (time != null) return;
    super.begin();
    _stack();
  }

  /// Opens the page: around its covers, or through the shape without any.
  @override
  void release(OpeningLanding? landing) {
    this.landing = landing;
    super.release(landing);
    _stack();
  }

  void _stack() {
    double width(int index) =>
        index < covers.length ? covers[index].rect.width : 0;
    _stacked = List.generate(math.max(kept.length, covers.length), (i) => i)
      ..sort((a, b) {
        final larger = width(b).compareTo(width(a));
        return larger != 0 ? larger : a - b;
      });
  }

  @override
  void follow(RenderBox root) {
    super.follow(root);
    landing?.follow(root);
  }

  /// How far a soft hole in the middle reaches, from when it starts to open
  /// until it is past the corners.
  double _hole(Size size, double start, double end) {
    final x = segment(at, start, end);
    return _reach(size) *
        (_bare
            ? .3 * x + .7 * math.pow(x, 2.6)
            : .35 * x + .65 * math.pow(x, 2.2));
  }

  static double _reach(Size size) =>
      size.bottomRight(Offset.zero).distance / 2 / .82;

  /// The hole in the field. Without covers it first becomes a shape around
  /// the mark, which is [mark] tall.
  double fieldHole(Size size, double mark) => !_opens
      ? 0
      : _bare
      ? mark * .98 * springAt(at, stiffness: 330, damping: .56) +
            _hole(size, .2, .68)
      : _hole(size, .34, .9);

  /// The hole in the tone that follows the field.
  double toneHole(Size size) => !_opens
      ? 0
      : _bare
      ? _hole(size, .25, .78)
      : _hole(size, .4, .98);

  double get fieldTurn => at * (_bare ? .7 : .6);
  double get toneTurn => -.35 + at * (_bare ? .9 : .8);

  @override
  _PageMove move(Size size) => _opens && _bare
      ? (scale: 1 + .07 * (1 - easeOut(segment(at, .25, .95))), down: 0)
      : _pageRests;

  /// When the mark leaves the middle, and how far it is on its way.
  @override
  double get leaves => _bare ? .24 : .4;
  double get flown => springAt(
    at - leaves,
    stiffness: _bare ? 130 : 110,
    damping: _bare ? .8 : .84,
  );

  /// How much of the page is still under its plain ground, on which the
  /// covers fly.
  @override
  double get ground => _bare ? 0 : 1 - smooth(segment(at, .84, 1.12));

  @override
  bool coversBar(Size size) => fieldHole(size, 0) * .84 < size.height / 2;

  @override
  bool holdsBack(Size size, Offset position) {
    if (time == null) return true;
    if (!_bare) return at < .7;
    return (position - size.center(Offset.zero)).distance >
        toneHole(size) * .84;
  }
}

class _MaterialOpeningPainter extends CustomPainter {
  _MaterialOpeningPainter(this.opening) : super(repaint: opening);

  final _MaterialOpening opening;

  static const _kinds = [
    SoftShape.cookie9,
    SoftShape.clover,
    SoftShape.cookie4,
    SoftShape.flower,
    SoftShape.cookie6,
    SoftShape.puff,
    SoftShape.sun,
    SoftShape.cookie12,
  ];

  @override
  bool? hitTest(Offset position) => opening.holdsBack(_size, position);
  Size _size = Size.zero;

  @override
  void paint(Canvas canvas, Size size) {
    _size = size;
    final field = opening.mark.field;
    final page = Offset.zero & size;
    final middle = page.center;
    if (opening.time == null) {
      canvas.drawRect(page, Paint()..color = field);
      opening.mark.paint(
        canvas,
        middle,
        opening.markHeight,
        1,
        OpeningBeat.at(opening.beat),
      );
      return;
    }
    final surface = PageGround.shown.value?.color ?? opening.scheme.surface;
    final tone = opening.toneHole(size);
    final flown = opening.flown;
    if (opening.ground > 0) {
      canvas.drawRect(
        page,
        Paint()..color = surface.withValues(alpha: opening.ground),
      );
    }
    _hideMark(canvas, surface, flown);
    _holed(
      canvas,
      page,
      tone,
      opening.toneTurn,
      Color.lerp(field, opening.mark.icon.bars, .36)!,
    );
    _holed(
      canvas,
      page,
      opening.fieldHole(size, opening.markHeight),
      opening.fieldTurn,
      field,
    );
    final small = math.min(1.0, size.shortestSide / 393);
    final wide = size.shortestSide >= 600;
    for (final index in opening._stacked) {
      _paintCover(
        canvas,
        index,
        middle,
        ring: wide ? 176 : 122 * small,
        half: wide ? 46 : 34 * small,
      );
    }
    _paintMark(canvas, middle, tone, flown);
  }

  /// [page] in [color], with a soft hole in its middle.
  void _holed(Canvas canvas, Rect page, double hole, double turn, Color color) {
    if (hole >= _MaterialOpening._reach(page.size)) return;
    final path = Path()..addRect(page);
    if (hole > .5) {
      path
        ..fillType = PathFillType.evenOdd
        ..addPath(
          placePath(
            SoftShape.cookie9.path,
            page.center.dx,
            page.center.dy,
            hole,
            turn,
          ),
          Offset.zero,
        );
    }
    canvas.drawPath(path, Paint()..color = color);
  }

  void _paintCover(
    Canvas canvas,
    int index,
    Offset middle, {
    required double ring,
    required double half,
  }) {
    final t = opening.at;
    final kept = opening.kept.elementAtOrNull(index);
    final cover = opening.covers.elementAtOrNull(index);
    // One that was not kept comes out once the page is ready.
    final circled = kept != null || opening.kept.isEmpty
        ? opening.circled
        : opening.ready;
    final late = index * .014;
    final out = springAt(circled - .02 - late, stiffness: 260, damping: .6);
    // One that lands under the bar goes as the bar comes.
    final gone = cover?.underBar ?? false
        ? segment(t, .84, 1)
        : segment(t, 1.06, 1.24);
    final shown = (out * 3).clamp(0.0, 1.0) * (1 - smooth(gone));
    if (shown < .01) return;
    final many = opening.kept.isEmpty
        ? opening.covers.length
        : opening.kept.length;
    final angle = index / many * math.pi * 2 - .6 + circled * .7;
    final kind = _kinds[index % _kinds.length].radii;
    // One that the page does not have goes back behind the mark.
    final stays = cover == null
        ? 1 - smooth(segment(opening.ready, 0, .28))
        : 1;
    final from =
        middle +
        Offset(math.sin(angle), -math.cos(angle)) * (ring * out * stays);
    final turn = angle * .3 + 1.2 * (1 - out);
    if (cover == null) {
      final side = half * math.max(0.0, out) * stays;
      if (kept == null || side < .5) return;
      canvas.save();
      canvas.clipPath(
        heroOutline(
          center: from,
          half: side,
          top: 0,
          bottom: 0,
          melt: 1,
          shape: kind,
          turn: turn,
        ),
      );
      _paintPicture(canvas, kept, from, side * 1.06, shown);
      canvas.restore();
      return;
    }
    final flown = springAt(
      t - opening.leaves - late,
      stiffness: 165,
      damping: .86,
    );
    final there = flown.clamp(0.0, 1.0);
    final to = cover.rect;
    final side = math.max(
      0.0,
      mix(half * out, to.shortestSide / 2, math.min(flown, 1.04)),
    );
    final center = Offset(
      mix(from.dx, to.center.dx, flown),
      mix(from.dy, to.center.dy, mix(flown, flown * flown.abs(), .4)),
    );
    final turned = smooth(segment(flown, .25, .95));
    final shape = cover.shape?.radii;
    final outline = heroOutline(
      center: center,
      half: side,
      top: cover.frame == null ? cover.corner : 0,
      bottom: cover.frame == null ? cover.corner : 0,
      melt: shape == null ? 1 - turned : 1,
      shape: shape == null
          ? kind
          : [
              for (final (i, radius) in kind.indexed)
                mix(radius, shape[i], turned),
            ],
      turn: (1 - there) * turn,
    );
    canvas.save();
    // A picture of the stage shows no more than its strip lets through.
    if (cover.frame case final frame?) {
      final across = mix(side * 1.3, frame.width / 2, there);
      canvas.clipRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(
              mix(from.dx, frame.center.dx, flown),
              center.dy + (frame.center.dy - to.center.dy) * there,
            ),
            width: across * 2,
            height: mix(side * 1.3, frame.height / 2, there) * 2,
          ),
          Radius.circular(math.min(across, mix(60, 30, there))),
        ),
      );
    }
    canvas.clipPath(outline);
    // A soft shape reaches a little beyond its square.
    final reach = side * (shape == null ? 1 + .06 * (1 - turned) : 1.06);
    // The page's own picture takes over from the small kept one on the way.
    final own = kept == null ? 1.0 : smooth(segment(flown, .05, .5));
    if (kept != null && own < 1) {
      _paintPicture(canvas, kept, center, reach, shown);
    }
    if (own > 0) {
      _paintPicture(canvas, cover.image, center, reach, shown * own);
    }
    canvas.restore();
  }

  void _paintPicture(
    Canvas canvas,
    ui.Image picture,
    Offset center,
    double reach,
    double opacity,
  ) => paintImage(
    canvas: canvas,
    rect: Rect.fromCircle(center: center, radius: reach),
    image: picture,
    fit: BoxFit.cover,
    opacity: opacity,
    filterQuality: FilterQuality.medium,
  );

  /// The page's own mark waits for the one that comes.
  void _hideMark(Canvas canvas, Color surface, double flown) {
    final landing = opening.landing;
    if (landing == null || flown > .997 && opening.at > 1) return;
    if (landing.place == OpeningPlace.home) {
      canvas.drawRect(landing.rect.inflate(3), Paint()..color = surface);
    }
  }

  void _paintMark(Canvas canvas, Offset middle, double tone, double flown) {
    final t = opening.at;
    final landing = opening.landing;
    final there = flown.clamp(0.0, 1.0);
    final rest = 1 - smooth(opening.ready / .2);
    final dip = math.sin(segment(t, 0, opening.leaves + .06) * math.pi);
    var center = middle;
    var height = opening.markHeight * (1 - .09 * dip);
    if (landing != null) {
      final to = landing.center;
      center = Offset(
        mix(middle.dx, to.dx, flown),
        mix(middle.dy, to.dy, mix(flown, there * there, .35)),
      );
      height = mix(height, landing.height, there);
    }
    // It takes the page's colour once the field has opened behind it.
    final passed =
        smooth(segment(tone - (center - middle).distance, -30, 34)) *
        smooth(segment(tone, 60, 130));
    final shown = switch (landing?.place) {
      null => 1 - smooth(segment(t, .4, .7)),
      OpeningPlace.tab => 1 - smooth(segment(flown, .7, .92)) * passed,
      OpeningPlace.home => 1.0,
    };
    opening.mark.paint(
      canvas,
      center,
      height,
      shown,
      OpeningBeat.at(opening.beat, rest),
      tint: (landing?.color ?? opening.scheme.onSurface, passed),
    );
  }

  @override
  bool shouldRepaint(_MaterialOpeningPainter oldDelegate) =>
      opening != oldDelegate.opening;
}
