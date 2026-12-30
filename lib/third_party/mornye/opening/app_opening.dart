// From Mornye (lib/widgets/opening/app_opening.dart and
// lib/widgets/opening/mornye_opening.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// phones and tablets only, with NocTune's icon on its own background; what it
// goes by is given by the app.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_look.dart';
import '../app_icon/app_icon_variant.dart';
import '../material/hero_shapes.dart';
import '../material/page_ground.dart';
import '../motion.dart';
import '../onboarding/onboarding_motion.dart' show springAt, easeOut;
import '../onboarding/onboarding_shapes.dart' show SoftShape, placePath;
import 'opening_beat.dart';
import 'opening_keep.dart';
import 'opening_places.dart';

part 'material_opening.dart';

/// How the app opens. The splash screen's field and mark stay while Home
/// loads and its covers, kept from the last start, come out from behind the
/// app's icon, which lifts off the field. Once Home has them too the page
/// grows out of the icon, and all of them go to their places on it.
///
/// A Home without covers, and any other tab the app starts on, opens straight
/// out of the icon. With [quiet] it only fades.
///
/// In the Material look the covers circle the mark, the field opens around
/// them through a soft shape, and the mark flies to its place on the page.
class AppOpening extends StatefulWidget {
  const AppOpening({
    super.key,
    required this.shown,
    required this.onHome,
    required this.quiet,
    required this.page,
    this.icon = AppIconVariant.brand,
    this.scale = 1,
    this.keep = const OpeningKeep(),
    required this.child,
  });

  /// Done once the system's splash screen no longer hides this. Null where
  /// there was none: the app is there at once.
  final Future<void>? shown;

  /// When nothing of an opening is on screen any more: a dialog over it would
  /// cut it short.
  static Future<void> get ended => _running?.future ?? Future.value();

  /// Whether the app starts on Home.
  final bool onHome;

  /// Whether it only fades: the first run, a slow device, reduced motion.
  final bool quiet;

  /// The background of the page.
  final Color page;

  /// The icon in whose colours the system's splash screen was.
  final AppIconVariant icon;

  /// How much larger the app is drawn than the system's splash screen.
  final double scale;
  final OpeningKeep keep;
  final Widget child;

  @override
  State<AppOpening> createState() => _AppOpeningState();
}

/// Runs from when an opening starts until it is over.
Completer<void>? _running;

class _AppOpeningState extends State<AppOpening>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  // The splash screen's own fade is over by then.
  static const _least = 0.12;

  /// How long the opening stays still for a splash screen that may be gone.
  static const _hidden = 0.5;

  /// How long the opening waits for Home's covers, with some of them there
  /// and at the most, and at the most while kept ones circle.
  static const _patience = 0.45;
  static const _limit = 0.75;
  static const _circling = 1.2;
  static const _checkEvery = .05;
  static const _fewest = 3;
  static const _keepsAfter = Duration(seconds: 3);

  /// The longest step of a frame: a late one slows the opening, but does not
  /// skip a part of it.
  static const _longestStep = 0.032;

  _Opening? _opening;
  bool _wrapped = false;
  bool _decided = false;
  bool _fetching = false;
  bool _overBar = true;
  final _pageMove = ValueNotifier<_PageMove>(_pageRests);
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  bool _shown = false;
  double? _shownAt;
  double _nextCheck = 0;
  OpeningKeep? _pendingKeep;
  Timer? _keeping;

  late final bool _material;
  int get _coverLimit => _material ? 12 : 8;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _start();
  }

  @override
  void didUpdateWidget(AppOpening oldWidget) {
    super.didUpdateWidget(oldWidget);
    _start();
  }

  void _start() {
    final quiet = widget.quiet || MediaQuery.disableAnimationsOf(context);
    if (!_decided) {
      _decided = true;
      final shown = widget.shown;
      if (shown == null) return;
      _wrapped = true;
      _material = context.isMaterialLook;
      final markHeight = 96 / widget.scale;
      final opening = _opening = _material && !quiet
          ? _MaterialOpening(
              markHeight: markHeight,
              icon: widget.icon,
              scheme: Theme.of(context).colorScheme,
            )
          : _Opening(quiet: quiet, markHeight: markHeight, icon: widget.icon);
      if (!quiet && widget.onHome) unawaited(_fetchKept(opening));
      OpeningCard.awaited = !quiet;
      _running = Completer();
      unawaited(shown.then((_) => _shown = true));
      _ticker.start();
    } else if ((_opening != null || _pendingKeep != null) &&
        (quiet || context.isMaterialLook != _material)) {
      // It may be asked for during the flight or after it, while covers are
      // still to be saved.
      _cancelKeep();
      if (_opening case final opening? when !opening.quiet) _finish(opening);
    }
    _opening?.page = widget.page;
    if (_opening case final _MaterialOpening opening) {
      opening.scheme = Theme.of(context).colorScheme;
    }
    _syncKeep();
  }

  @override
  void dispose() {
    OpeningCard.awaited = false;
    _end();
    _ticker.dispose();
    _pageMove.dispose();
    _cancelKeep();
    _opening?.dispose();
    super.dispose();
  }

  Future<void> _fetchKept(_Opening opening) async {
    _fetching = true;
    final kept = await widget.keep.load(maxPictures: _coverLimit);
    _fetching = false;
    if (_opening == opening && opening.time == null && kept.length >= _fewest) {
      opening.kept = kept;
      return;
    }
    for (final picture in kept) {
      picture.dispose();
    }
  }

  void _tick(Duration elapsed) {
    final opening = _opening!;
    final step = math.min(
      _longestStep,
      (elapsed - _last).inMicroseconds / Duration.microsecondsPerSecond,
    );
    _last = elapsed;
    opening.advance(step);
    final root = context.findRenderObject();
    if (root is! RenderBox || !root.hasSize) return;
    final waited = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    if (_shown || waited >= _hidden) _shownAt ??= waited;
    if (opening.released) {
      opening.follow(root);
    } else if (waited - (_shownAt ?? waited) >= _least) {
      if (_ready(root, waited)) {
        OpeningCard.awaited = false;
        opening.release(
          opening is _MaterialOpening ? openingLanding(root) : null,
        );
      } else if (opening.kept.isNotEmpty) {
        opening.begin();
      }
    }
    if (opening.isOver) {
      setState(() => _finish(opening));
      _keep(opening);
      return;
    }
    _pageMove.value = opening.move(root.size);
    final overBar = opening.coversBar(root.size);
    if (overBar != _overBar) setState(() => _overBar = overBar);
    opening.changed();
  }

  void _end() {
    _running?.complete();
    _running = null;
  }

  void _finish(_Opening opening) {
    OpeningCard.awaited = false;
    _end();
    _ticker.stop();
    _opening = null;
    _pageMove.value = _pageRests;
    // The painter still holds the pictures until the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => opening.dispose());
  }

  /// Whether the page is ready to be shown, after [waited] seconds.
  bool _ready(RenderBox root, double waited) {
    final opening = _opening!;
    if (opening.quiet) return true;
    final home = OpeningSpot.home;
    // Another page may come first: a different start tab, or a dialog.
    if (home == null ||
        !home.hasMusic ||
        Navigator.of(home.context, rootNavigator: true).canPop()) {
      return true;
    }
    final kept = opening.kept.length;
    final limit = kept == 0 && !_fetching ? _limit : _circling;
    // Searching the element tree is independent of the display refresh rate.
    // Always make the last check at the deadline.
    if (waited < _nextCheck && waited < limit) return false;
    _nextCheck = waited + _checkEvery;
    final (:covers, :waiting) = _look(home.context, root);
    final count = covers.length;
    // The large cards of the glass look leave a phone room for four covers.
    final some = count >= (_material ? _fewest + 2 : _fewest);
    final enough =
        count == _most(root) ||
        // As many as last time will do: an album may have no cover at all.
        some && count >= kept && waited >= _patience * (kept == 0 ? 1 : 2) ||
        some &&
            waiting == 0 &&
            (count >= kept || waited >= _patience * 2) &&
            waited >= _patience / 2;
    if (!enough && waited < limit) return false;
    if (count >= _fewest) opening.take(covers);
    return true;
  }

  static bool _isPhone(RenderBox root) => root.size.shortestSide < 600;
  int _most(RenderBox root) =>
      _isPhone(root) ? (_material ? 8 : 6) : _coverLimit;

  ({List<OpeningCover> covers, int waiting}) _look(
    BuildContext home,
    RenderBox root,
  ) => openingCovers(
    home,
    root,
    most: _most(root),
    stage: !_material
        ? null
        : _isPhone(root)
        ? 2
        : 3,
  );

  /// Keeps Home's covers for the next start, a little later if it did not
  /// have them in time.
  void _keep(_Opening opening) {
    if (opening.quiet) return;
    final keep = widget.keep;
    if (opening.covers.isNotEmpty) {
      final home = OpeningSpot.home;
      final root = context.findRenderObject();
      final now = home == null || root is! RenderBox || !root.hasSize
          ? const <OpeningCover>[]
          : _look(home.context, root).covers;
      unawaited(
        keep.save([
          // The next start then waits for one that was late this time.
          if (now.length > opening.covers.length)
            for (final cover in now) (cover..take()).image
          else
            for (final cover in opening.covers) cover.image.clone(),
        ]),
      );
      return;
    }
    _pendingKeep = keep;
    WidgetsBinding.instance.addObserver(this);
    _syncKeep();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _syncKeep();

  void _cancelKeep() {
    if (_pendingKeep == null) return;
    WidgetsBinding.instance.removeObserver(this);
    _pendingKeep = null;
    _keeping?.cancel();
    _keeping = null;
  }

  // Home can still look current when the app has stopped drawing frames.
  // Give it time to settle on return before looking for covers.
  void _syncKeep() {
    final keep = _pendingKeep;
    if (keep == null) return;
    if (!WidgetsBinding.instance.framesEnabled ||
        !TickerMode.valuesOf(context).enabled) {
      _keeping?.cancel();
      _keeping = null;
      return;
    }
    _keeping ??= Timer(_keepsAfter, () {
      _cancelKeep();
      final home = OpeningSpot.home;
      final root = context.findRenderObject();
      if (home == null || root is! RenderBox || !root.hasSize) return;
      final covers = _look(home.context, root).covers;
      if (covers.length < _fewest) return;
      unawaited(keep.save([for (final cover in covers) (cover..take()).image]));
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_wrapped) return widget.child;
    final opening = _opening;
    Widget? field;
    if (opening != null) {
      field = CustomPaint(
        painter: opening is _MaterialOpening
            ? _MaterialOpeningPainter(opening)
            : _OpeningPainter(opening),
      );
      if (_overBar) {
        field = AnnotatedRegion<SystemUiOverlayStyle>(
          value: opening.barStyle,
          child: field,
        );
      }
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        // Without covers the page grows with the icon.
        ValueListenableBuilder<_PageMove>(
          valueListenable: _pageMove,
          builder: (context, move, page) => Transform(
            alignment: Alignment.center,
            // As one picture: drawing its words at a new size in every frame
            // is slow.
            filterQuality: move == _pageRests ? null : FilterQuality.medium,
            transform: Matrix4.diagonal3Values(move.scale, move.scale, 1)
              ..setEntry(1, 3, move.down),
            child: page,
          ),
          child: RepaintBoundary(child: widget.child),
        ),
        if (field != null)
          RepaintBoundary(
            key: const ValueKey('app-opening'),
            child: ExcludeSemantics(child: field),
          ),
      ],
    );
  }
}

/// How large the page is drawn, and how far below its place.
typedef _PageMove = ({double scale, double down});

const _PageMove _pageRests = (scale: 1, down: 0);

/// The state of the opening at one moment. The mark's icon lifts off the
/// field and grows into the page, as an app grows out of its icon. On Home its
/// covers first stand in a turned row behind the icon; they turn to the front
/// on the way to their places.
class _Opening extends ChangeNotifier {
  _Opening({
    required this.quiet,
    required this.markHeight,
    required AppIconVariant icon,
  }) : mark = OpeningMark(icon);

  final OpeningMark mark;

  static const _quietLength = 0.22;
  static const _corner = 44.0;

  /// The corner of the icon, as a part of its side.
  static const _tileCorner = .22;

  /// Where the covers stand until Home has them too.
  double get _circle => .3;

  /// The mark's height, as on Android's and iOS's own first screen.
  final double markHeight;

  /// Whether it only fades.
  final bool quiet;
  late Color page;

  /// Seconds the bars have played.
  double beat = 0;

  /// The moment of the opening in seconds, null while only the bars play.
  double? time;

  /// Seconds the covers have been out.
  double circled = 0;

  /// Whether the page is ready to be shown, and for how many seconds.
  bool released = false;
  double ready = 0;

  /// The covers of the last start, and those of the page once it is ready.
  List<ui.Image> kept = const [];
  List<OpeningCover> covers = const [];

  double get at => time ?? 0;
  bool get _opens => !quiet && time != null;
  bool get _bare => released && covers.isEmpty;

  /// When the page starts to grow, and when it is all over.
  double get leaves => _bare ? .16 : .32;
  double get _end => quiet ? _quietLength : leaves + (_bare ? .84 : 1.0);
  bool get isOver => released && at >= _end;

  double get opacity =>
      quiet && time != null ? 1 - smooth(time! / _quietLength) : 1;

  void advance(double step) {
    beat += step;
    final time = this.time;
    if (time == null) return;
    final paced = step / MotionPace.timeScale;
    circled += paced;
    if (released) ready += paced;
    this.time = released ? time + paced : math.min(_circle, time + paced);
  }

  /// Lets the kept covers come out while the page gets ready.
  void begin() => time ??= 0;

  /// Opens the page: under its covers, or with the icon without any.
  void release(OpeningLanding? landing) {
    released = true;
    if (time == null || covers.isEmpty) time = 0;
  }

  void take(List<OpeningCover> found) {
    covers = found;
    for (final cover in covers) {
      cover.take();
    }
  }

  void follow(RenderBox root) {
    for (final cover in covers) {
      cover.follow(root);
    }
  }

  void changed() => notifyListeners();

  /// A spring without a bounce, [length] seconds long to the eye.
  static double settle(double t, double length) {
    if (t <= 0) return 0;
    final x = math.pi * 2 / length * t;
    return 1 - (1 + x) * math.exp(-x);
  }

  double get iconSide => markHeight * 1.5;

  /// How far the icon is off the field, and how much of the page's size it
  /// has.
  double get lifted => smooth(circled / .22);
  double get grown => settle(at - leaves, .56);

  /// How far a cover, [step] places from the icon, is on its way to the page.
  double flight(int step, double length) =>
      settle(at - leaves - step * .02, length);

  /// How far the page's own [cover] has taken over from the one that flew.
  /// One under the glass bar does so earlier, so that it does not lie on it.
  double landed(OpeningCover cover) => cover.underBar
      ? segment(at, leaves + .52, leaves + .68)
      : segment(at, leaves + .78, leaves + .94);

  RRect window(Size size) {
    final side = iconSide;
    final p = grown;
    final corner = mix(
      mix(side * _tileCorner, _corner, segment(p, 0, .5)),
      0,
      smooth(segment(p, .9, 1)),
    );
    return RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: size.center(Offset.zero),
        width: mix(side, size.width, p),
        height: mix(side, size.height, p),
      ),
      Radius.circular(corner),
    );
  }

  /// The page fills the icon it grows out of, from its top down.
  _PageMove move(Size size) {
    if (!_opens || !_bare) return _pageRests;
    // A little over its edge, which would show as a dark line.
    final over = math.min(1.0, (1 - grown) * 100);
    final window = this.window(size).inflate(over);
    final scale = math.max(
      window.width / size.width,
      window.height / size.height,
    );
    return (scale: scale, down: window.top - size.height / 2 * (1 - scale));
  }

  /// How much of the page is still under its plain ground, on which the
  /// covers fly.
  double get ground =>
      _bare ? 0 : 1 - smooth(segment(at, leaves + .24, leaves + .56));

  bool coversBar(Size size) =>
      quiet ? opacity > .5 : !_opens || window(size).top > 24;

  /// The page takes a finger as soon as it can be seen.
  bool holdsBack(Size size, Offset position) =>
      time == null || !quiet && (_bare ? grown < .5 : ground > .5);

  /// Light icons on a dark field, dark ones on the white icon's.
  late final barStyle = () {
    final field = ThemeData.estimateBrightnessForColor(mark.field);
    final icons = field == Brightness.dark ? Brightness.light : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: icons,
      statusBarBrightness: field,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: icons,
      systemNavigationBarContrastEnforced: false,
    );
  }();

  @override
  void dispose() {
    for (final cover in covers) {
      cover.dispose();
    }
    for (final picture in kept) {
      picture.dispose();
    }
    covers = const [];
    kept = const [];
    super.dispose();
  }
}

class _OpeningPainter extends CustomPainter {
  _OpeningPainter(this.opening) : super(repaint: opening);

  final _Opening opening;

  /// How far the covers of the row are turned to the middle.
  static const _turn = 58 / 180 * math.pi;

  @override
  bool? hitTest(Offset position) => opening.holdsBack(Size.zero, position);

  @override
  void paint(Canvas canvas, Size size) {
    final page = Offset.zero & size;
    if (opening.quiet || opening.time == null) {
      final opacity = opening.opacity;
      canvas.drawRect(
        page,
        Paint()..color = opening.mark.field.withValues(alpha: opacity),
      );
      opening.mark.paint(
        canvas,
        page.center,
        opening.markHeight,
        opacity,
        OpeningBeat.at(opening.beat),
      );
      return;
    }
    final surface = opening.page;
    if (opening.ground > 0) {
      canvas.drawRect(
        page,
        Paint()..color = surface.withValues(alpha: opening.ground),
      );
    }
    // The page's own covers stay hidden until these have come to their places.
    for (final cover in opening.covers) {
      if (opening.landed(cover) > 0) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(cover.rect, Radius.circular(cover.corner)),
        Paint()..color = surface,
      );
    }
    final window = opening.window(size);
    if (opening.grown < .9985) {
      canvas.drawDRRect(
        RRect.fromRectAndRadius(page, Radius.zero),
        _within(window, page),
        Paint()..color = opening.mark.field,
      );
    }
    final count = math.max(opening.kept.length, opening.covers.length);
    for (var index = count - 1; index >= 0; index--) {
      _paintCover(canvas, size, index);
    }
    _paintIcon(canvas, window);
    _paintMark(canvas, page.center);
  }

  /// The hole may not reach over the edge of the field.
  static RRect _within(RRect window, Rect page) =>
      page.contains(window.outerRect.topLeft) &&
          page.contains(window.outerRect.bottomRight)
      ? window
      : RRect.fromRectAndCorners(
          window.outerRect.intersect(page),
          topLeft: window.tlRadius,
          topRight: window.trRadius,
          bottomLeft: window.blRadius,
          bottomRight: window.brRadius,
        );

  /// The icon on top of the row, which fades as it becomes the page.
  void _paintIcon(Canvas canvas, RRect window) {
    final p = opening.grown;
    final lifted = opening.lifted;
    final shade = lifted * (1 - smooth(segment(p, .2, .9)));
    if (shade > 0) {
      canvas
        ..save()
        ..clipPath(
          Path()
            ..fillType = PathFillType.evenOdd
            ..addRect(window.outerRect.inflate(90))
            ..addRRect(window),
        )
        ..drawRRect(
          window.shift(const Offset(0, 12)),
          Paint()
            ..color = Colors.black.withValues(alpha: .34 * shade)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22),
        )
        ..restore();
    }
    final shown = 1 - smooth(segment(p, .03, .45));
    if (shown <= 0) return;
    // Its own background comes out of the field, lit from above.
    canvas.drawRRect(
      window,
      Paint()..color = opening.mark.field.withValues(alpha: shown),
    );
    opening.mark.paintTile(canvas, window, shown * lifted);
    Color tone(double by) =>
        Colors.white.withValues(alpha: by * lifted * shown);
    canvas.drawRRect(
      window,
      Paint()
        ..shader = ui.Gradient.linear(
          window.outerRect.topCenter,
          window.outerRect.bottomCenter,
          [tone(.17), tone(.07)],
        ),
    );
  }

  void _paintMark(Canvas canvas, Offset middle) {
    final p = opening.grown;
    final shown = 1 - smooth(segment(p, .02, .34));
    if (shown <= 0) return;
    opening.mark.paint(
      canvas,
      middle,
      opening.markHeight * (1 - .1 * opening.lifted) * (1 + 1.1 * p),
      shown,
      OpeningBeat.at(opening.beat, 1 - smooth(opening.ready / .2)),
    );
  }

  void _paintCover(Canvas canvas, Size size, int index) {
    final kept = opening.kept.elementAtOrNull(index);
    final cover = opening.covers.elementAtOrNull(index);
    // The first two stand next to the icon, the others behind them.
    final hand = index.isEven ? -1.0 : 1.0;
    final step = index ~/ 2;
    // One that was not kept comes out once the page is ready.
    final since = kept != null || opening.kept.isEmpty
        ? opening.circled
        : opening.ready;
    final out = _Opening.settle(since - .02 - step * .045, .46);
    if (out <= 0) return;
    // One that the page does not have goes back behind the icon.
    final stays = cover == null
        ? 1 - smooth(segment(opening.ready, 0, .3))
        : 1.0;
    final landed = cover == null ? 0.0 : smooth(opening.landed(cover));
    final shown = (stays * 2).clamp(0.0, 1.0) * (1 - landed);
    if (shown <= 0) return;

    final wide = size.shortestSide >= 600;
    final side = wide ? 176.0 : 132 * math.min(1.0, size.shortestSide / 393);
    final icon = opening.iconSide;
    final away =
        icon * .5 +
        side * (.3 + step * .42) * (1 + .06 * smooth(opening.circled / 1.4));
    final row = Offset(
      size.width / 2 + hand * away * out * stays,
      size.height / 2,
    );
    final small = side * (1 - .06 * step) * (.8 + .2 * out);
    // One under the glass bar is there sooner, as it has to go sooner.
    final pace = cover?.underBar ?? false ? .74 : 1.0;
    final p = cover == null ? 0.0 : opening.flight(step, .5 * pace);
    final to = cover?.rect ?? Rect.zero;
    final box = Rect.fromCenter(
      center: Offset.zero,
      width: mix(small, to.width, p),
      height: mix(small, to.height, p),
    );
    final center = cover == null
        ? row
        : Offset(
            mix(row.dx, to.center.dx, p),
            mix(row.dy, to.center.dy, opening.flight(step, .54 * pace)),
          );
    final turned = cover == null ? 1.0 : 1 - opening.flight(step, .42 * pace);
    final outline = RRect.fromRectAndRadius(
      box,
      Radius.circular(mix(12, cover?.corner ?? 12, p)),
    );
    // Each is seen from right in front of it, so both sides look alike.
    final view = Matrix4.translationValues(center.dx, center.dy, 0)
      ..multiply(
        Matrix4.identity()
          ..setEntry(3, 2, .0024)
          ..rotateY(hand * _turn * turned),
      );
    canvas
      ..save()
      ..transform(view.storage);
    final rests = 1 - p;
    if (rests > .01) {
      canvas.drawRRect(
        outline.shift(const Offset(0, 8)),
        Paint()
          ..color = Colors.black.withValues(alpha: .3 * rests * shown)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
      );
    }
    canvas.clipRRect(outline);
    // The page's own picture takes over from the small kept one on the way.
    final own = kept == null ? 1.0 : smooth(segment(p, .05, .5));
    if (kept != null && own < 1) _picture(canvas, kept, box, shown);
    if (cover != null && own > 0) {
      _picture(canvas, cover.image, box, shown * own);
    }
    // Those further back stand in the shade of the ones before them.
    if (rests > .01) {
      canvas.drawRect(
        box,
        Paint()
          ..color = Colors.black.withValues(
            alpha: (.08 + .12 * step) * rests * shown,
          ),
      );
    }
    canvas.restore();
  }

  static void _picture(Canvas canvas, ui.Image image, Rect box, double shown) {
    final whole = Size(image.width.toDouble(), image.height.toDouble());
    final part = applyBoxFit(BoxFit.cover, whole, box.size).source;
    canvas.drawImageRect(
      image,
      Alignment.center.inscribe(part, Offset.zero & whole),
      box,
      Paint()
        ..color = Colors.black.withValues(alpha: shown)
        ..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_OpeningPainter oldDelegate) =>
      opening != oldDelegate.opening;
}
