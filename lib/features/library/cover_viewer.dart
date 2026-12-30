// From Mornye (lib/widgets/cover_viewer.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// only the phone's glass look, with the cover read from the song's own file.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageDescriptor, ImmutableBuffer;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/noc_theme.dart';
import '../../core/tr.dart';
import '../../core/widgets/glass_circle.dart';
import '../../core/widgets/glass_tap.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/motion.dart';
import '../settings/settings_controller.dart';
import 'cover_file.dart';
import 'share.dart';

/// The longest side a cover is decoded at: larger pictures cost memory
/// without showing more on any screen the app runs on.
const _maxDecodeSide = 4096;
const _doubleTapScale = 2.5;
const _maxScale = 8.0;

/// Where a page shows a cover, and the corners it cuts it with.
typedef CoverOrigin = ({Rect rect, double radius});

/// Opens a cover full screen, at the largest size there is: the picture in
/// [songFile], else [cover]. [origin] finds the tapped cover, which [onAway]
/// takes off its page while the viewer has it.
Future<void> openCoverViewer(
  BuildContext context, {
  required String? cover,
  String? songFile,
  required String title,
  String? artist,
  CoverOrigin? Function()? origin,
  ValueChanged<bool>? onAway,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final from = origin?.call();
  final lifts = from != null && !MediaQuery.disableAnimationsOf(context);
  final route = _CoverViewerRoute(
    builder: (_) => CoverViewer(
      cover: cover,
      songFile: songFile,
      title: title,
      artist: artist,
      origin: lifts ? from : null,
      findOrigin: lifts ? origin : null,
      onLeft: () => onAway?.call(false),
    ),
  );
  if (lifts) {
    onAway?.call(true);
    unawaited(route.completed.whenComplete(() => onAway?.call(false)));
  }
  await navigator.push(route);
}

/// A cover that opens the viewer on a tap.
class CoverViewerTap extends StatefulWidget {
  const CoverViewerTap({
    super.key,
    required this.cover,
    this.songFile,
    required this.title,
    this.artist,
    required this.radius,
    required this.child,
  });

  final String? cover;
  final String? songFile;
  final String title;
  final String? artist;
  final double radius;
  final Widget child;

  @override
  State<CoverViewerTap> createState() => _CoverViewerTapState();
}

class _CoverViewerTapState extends State<CoverViewerTap> {
  /// Whether the viewer has the cover; the page leaves its place empty.
  bool _away = false;

  CoverOrigin? _origin() {
    if (!mounted) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    return (rect: rect, radius: widget.radius * rect.width / box.size.width);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.cover?.isEmpty ?? true) return widget.child;
    return Semantics(
      button: true,
      label: tr('View cover'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => openCoverViewer(
          context,
          cover: widget.cover,
          songFile: widget.songFile,
          title: widget.title,
          artist: widget.artist,
          origin: _origin,
          onAway: (away) {
            if (mounted && away != _away) setState(() => _away = away);
          },
        ),
        child: Visibility.maintain(visible: !_away, child: widget.child),
      ),
    );
  }
}

class _CoverViewerRoute extends PopupRoute<void> {
  _CoverViewerRoute({required this.builder});

  final WidgetBuilder builder;

  // The viewer draws its own backdrop, which fades as it is dragged away.
  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => tr('View cover');

  bool get _still => MediaQuery.disableAnimationsOf(navigator!.context);

  @override
  Duration get transitionDuration => _still
      ? const Duration(milliseconds: 150)
      : SettlingCurve.of(MornyeMotion.slowSpring).duration;

  @override
  Duration get reverseTransitionDuration => _still
      ? const Duration(milliseconds: 150)
      : MornyeMotion.standard.duration;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => builder(context);

  // The viewer moves its parts itself.
  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

/// A cover full screen over a dark backdrop: pinch or double tap zoom it, a
/// drag pans it while zoomed, and else closes it. Save and Share act on the
/// picture shown.
class CoverViewer extends ConsumerStatefulWidget {
  const CoverViewer({
    super.key,
    required this.cover,
    this.songFile,
    required this.title,
    this.artist,
    this.origin,
    this.findOrigin,
    this.onLeft,
    this.load = loadFullCover,
  });

  final String? cover;
  final String? songFile;
  final String title;
  final String? artist;
  final CoverOrigin? origin;

  /// Finds the cover again for the way back, as the page may have turned.
  final CoverOrigin? Function()? findOrigin;

  /// Called when the viewer closes without flying back to its cover.
  final VoidCallback? onLeft;
  final Future<Uint8List?> Function({String? cover, String? songFile}) load;

  @override
  ConsumerState<CoverViewer> createState() => _CoverViewerState();
}

class _CoverViewerState extends ConsumerState<CoverViewer>
    with TickerProviderStateMixin {
  final _transform = TransformationController();
  late final AnimationController _zoom = AnimationController(vsync: this);
  late final AnimationController _settle = AnimationController.unbounded(
    vsync: this,
  );
  final _drag = ValueNotifier<Offset>(Offset.zero);
  Animation<Matrix4>? _zoomTween;
  CurvedAnimation? _progress;
  Animation<double>? _route;
  Offset _settleFrom = Offset.zero;
  Offset? _doubleTapAt;
  bool _dragging = false;
  bool _zoomed = false;
  bool _chrome = true;
  bool _busy = false;
  bool _flyBack = true;

  late CoverOrigin? _origin = widget.origin;
  Uint8List? _full;
  bool _missing = false;
  double _aspect = 1;
  Rect _imageRect = Rect.zero;
  Size _viewport = Size.zero;

  /// The cover as the pages show it, until the full picture is in.
  late final _preview = coverImage(widget.cover);

  @override
  void initState() {
    super.initState();
    _transform.addListener(_onTransform);
    _zoom.addListener(() {
      final tween = _zoomTween;
      if (tween != null) _transform.value = tween.value;
    });
    _settle.addListener(() => _drag.value = _settleFrom * _settle.value);
    unawaited(_load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context)?.animation;
    if (route != null && !identical(route, _route)) {
      _route = route;
      _progress?.dispose();
      final still = _reduceMotion;
      _progress = CurvedAnimation(
        parent: route,
        curve: still
            ? Curves.linear
            : SettlingCurve.of(MornyeMotion.slowSpring),
        reverseCurve: still ? Curves.linear : MornyeMotion.standard.leaving,
      );
    }
  }

  Future<void> _load() async {
    final full = await widget.load(
      cover: widget.cover,
      songFile: widget.songFile,
    );
    if (!mounted) return;
    var aspect = 1.0;
    if (full != null) {
      try {
        final buffer = await ImmutableBuffer.fromUint8List(full);
        final size = await ImageDescriptor.encoded(buffer);
        aspect = size.width / math.max(1, size.height);
        size.dispose();
        buffer.dispose();
      } on Exception {
        // Shown as far as it can be, as a square.
      }
      if (!mounted) return;
    }
    setState(() {
      _full = full;
      _missing = full == null;
      _aspect = aspect;
    });
  }

  void _onTransform() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  @override
  void dispose() {
    _progress?.dispose();
    _transform.dispose();
    _zoom.dispose();
    _settle.dispose();
    _drag.dispose();
    super.dispose();
  }

  bool get _reduceMotion => MediaQuery.disableAnimationsOf(context);

  void _close() => Navigator.of(context).maybePop();

  // Double tap: zoom into the tapped point, or back out when zoomed.
  void _toggleZoom() {
    final at = _doubleTapAt ?? _imageRect.center;
    final target = _zoomed
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(
              -at.dx * (_doubleTapScale - 1),
              -at.dy * (_doubleTapScale - 1),
              0,
              1,
            )
            ..scaleByDouble(_doubleTapScale, _doubleTapScale, 1, 1));
    if (_reduceMotion) {
      _transform.value = target;
      return;
    }
    final motion = MornyeMotion.standard;
    _zoomTween = Matrix4Tween(
      begin: _transform.value,
      end: target,
    ).chain(CurveTween(curve: motion.curve)).animate(_zoom);
    _zoom
      ..duration = motion.duration
      ..forward(from: 0);
  }

  void _onInteractionStart(ScaleStartDetails details) {
    _settle.stop();
    _dragging = !_zoomed && details.pointerCount == 1;
  }

  void _onInteractionUpdate(ScaleUpdateDetails details) {
    if (!_dragging) return;
    if (details.pointerCount > 1 || _zoomed) {
      _dragging = false;
      _settleBack(Offset.zero);
      return;
    }
    _drag.value += details.focalPointDelta;
  }

  void _onInteractionEnd(ScaleEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    final offset = _drag.value;
    final velocity = details.velocity.pixelsPerSecond;
    final far = offset.dy.abs() > math.min(120.0, _viewport.height * 0.15);
    final flung = velocity.dy.abs() > 700 && velocity.dy.sign == offset.dy.sign;
    if (far || flung) {
      HapticFeedback.lightImpact();
      _close();
    } else {
      _settleBack(velocity);
    }
  }

  // Back to rest from where the finger left it, at the finger's speed.
  void _settleBack(Offset velocity) {
    final from = _drag.value;
    if (from == Offset.zero) return;
    if (_reduceMotion) {
      _drag.value = Offset.zero;
      return;
    }
    _settleFrom = from;
    // The finger's speed along the way back, in drags per second.
    final distance = from.distance;
    final speed =
        (velocity.dx * from.dx + velocity.dy * from.dy) / (distance * distance);
    _settle.animateWith(
      SpringSimulation(
        MornyeMotion.standardSpring,
        1,
        0,
        speed.clamp(-20.0, 20.0),
      ),
    );
  }

  /// Runs [work] on the full picture and says how it went.
  Future<void> _act(
    Future<String?> Function(Uint8List picture) work,
    String failed,
  ) async {
    final full = _full;
    if (_busy || full == null) return;
    setState(() => _busy = true);
    String? message;
    try {
      message = await work(full);
    } on Exception {
      message = failed;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (message == null) return;
    _messenger.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  final _messenger = GlobalKey<ScaffoldMessengerState>();

  String get _name => songShareText(widget.title, widget.artist);

  Rect _fit(Rect area) {
    if (area.isEmpty) return area;
    final width = math.min(area.width, area.height * _aspect);
    return Rect.fromCenter(
      center: area.center,
      width: width,
      height: width / _aspect,
    );
  }

  /// How far a drag has taken the picture toward closing, 0 to 1.
  double get _dragFraction => _viewport.height <= 0
      ? 0
      : (_drag.value.dy.abs() / (_viewport.height * 0.5)).clamp(0.0, 1.0);

  bool get _closing => _route?.status == AnimationStatus.reverse;

  /// Whether the picture moves between its page and its rest now.
  bool get _flies => _origin != null && (!_closing || _flyBack);

  /// The picture's place now, between the page's cover and its rest.
  CoverOrigin get _place {
    final rest = _imageRect;
    final t = _progress?.value ?? 1;
    final shrink = 1 - 0.25 * _dragFraction;
    final resting = Rect.fromCenter(
      center: rest.center + _drag.value,
      width: rest.width * shrink,
      height: rest.height * shrink,
    );
    if (_flies) {
      final (:rect, :radius) = _origin!;
      return (
        rect: Rect.lerp(rect, resting, t)!,
        radius: math.max(0, radius * (1 - t)),
      );
    }
    final scale = _reduceMotion ? 1.0 : 0.92 + 0.08 * t;
    return (
      rect: Rect.fromCenter(
        center: resting.center,
        width: resting.width * scale,
        height: resting.height * scale,
      ),
      radius: 0,
    );
  }

  /// How large the picture is in [rect], which it fills without stretching.
  double _scaleIn(Rect rect) =>
      math.max(rect.width / _imageRect.width, rect.height / _imageRect.height);

  /// [_place] as a transform of the picture's resting box.
  Matrix4 _flight() {
    final rest = _imageRect;
    if (rest.isEmpty) return Matrix4.identity();
    final rect = _place.rect;
    final scale = _scaleIn(rect);
    final corner = rect.center - rest.center * scale;
    return Matrix4.identity()
      ..translateByDouble(corner.dx, corner.dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  /// Cuts the picture as its page does where it leaves and lands.
  Widget _cut(Widget picture) => AnimatedBuilder(
    animation: Listenable.merge([_progress, _drag]),
    child: picture,
    builder: (context, picture) {
      final rest = _imageRect.size;
      if (rest.isEmpty) return ClipRRect(child: picture);
      final (:rect, :radius) = _place;
      final scale = _scaleIn(rect);
      final size = rect.size / scale;
      return ClipRRect(
        clipper: _PictureCut(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: rest.center(Offset.zero),
              width: size.width,
              height: size.height,
            ),
            Radius.circular(radius / scale),
          ),
        ),
        child: picture,
      );
    },
  );

  Widget _picture() {
    final preview = _preview;
    final full = _full;
    const placeholder = ColoredBox(
      color: Color(0xFF1C1C1E),
      child: Center(
        child: LookIcon(CupertinoIcons.music_note_2, size: 64, color: Colors.grey),
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (preview == null)
          placeholder
        else
          Image(
            image: preview,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => placeholder,
          ),
        if (full != null)
          Image(
            image: ResizeImage(
              MemoryImage(full),
              width: _maxDecodeSide,
              height: _maxDecodeSide,
              policy: ResizeImagePolicy.fit,
            ),
            fit: BoxFit.contain,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            frameBuilder: (_, child, frame, synchronous) => AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: synchronous || _reduceMotion
                  ? Duration.zero
                  : MornyeMotion.effects.duration,
              child: child,
            ),
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
      ],
    );
  }

  Widget _toolbar() {
    final canAct = _full != null && !_busy;
    Widget button(IconData icon, String label, VoidCallback? onTap) => Opacity(
      opacity: onTap == null ? 0.4 : 1,
      child: IgnorePointer(
        ignoring: onTap == null,
        child: GlassTap(
          label: label,
          onTap: onTap ?? () {},
          child: GlassCircle(icon, blurBackdrop: true),
        ),
      ),
    );
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: Row(
          spacing: 10,
          children: [
            button(CupertinoIcons.xmark, tr('Close'), _close),
            const Spacer(),
            button(
              CupertinoIcons.share,
              tr('Share cover'),
              canAct
                  ? () => _act((picture) async {
                      await sharePicture(picture, _name);
                      return null;
                    }, tr("The cover can't be shared"))
                  : null,
            ),
            button(
              CupertinoIcons.arrow_down_to_line,
              tr('Save cover'),
              canAct
                  ? () => _act(
                      (picture) async => await savePicture(picture, _name)
                          ? tr('Cover saved')
                          : null,
                      tr("The cover can't be saved"),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress ?? kAlwaysCompleteAnimation;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) return;
        final find = widget.findOrigin;
        if (find != null) _origin = find();
        // A zoomed picture would shrink as a cut-out: it fades instead.
        _flyBack = !_zoomed && _origin != null;
        if (!_flyBack) widget.onLeft?.call();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Theme(
          data: buildNocTheme(
            Brightness.dark,
            ref.read(settingsProvider).accent,
          ),
          child: ScaffoldMessenger(
            key: _messenger,
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: LayoutBuilder(
                builder: (context, constraints) {
                  _viewport = constraints.biggest;
                  _imageRect = _fit(
                    MediaQuery.paddingOf(context)
                        .deflateRect(Offset.zero & _viewport),
                  );
                  final picture = GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onDoubleTapDown: (details) =>
                        _doubleTapAt = details.localPosition,
                    onDoubleTap: _toggleZoom,
                    onTap: () => setState(() => _chrome = !_chrome),
                    child: InteractiveViewer(
                      transformationController: _transform,
                      minScale: 1,
                      maxScale: _maxScale,
                      clipBehavior: Clip.none,
                      onInteractionStart: _onInteractionStart,
                      onInteractionUpdate: _onInteractionUpdate,
                      onInteractionEnd: _onInteractionEnd,
                      child: SizedBox.fromSize(
                        size: _viewport,
                        child: Stack(
                          children: [
                            Positioned.fromRect(
                              rect: _imageRect,
                              child: Semantics(
                                image: true,
                                label: _missing && _preview == null
                                    ? tr('{name}, no cover', {'name': _name})
                                    : _name,
                                child: _cut(RepaintBoundary(child: _picture())),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                  return AnimatedBuilder(
                    animation: Listenable.merge([progress, _drag]),
                    child: AnimatedOpacity(
                      opacity: _chrome ? 1 : 0,
                      duration: _reduceMotion
                          ? Duration.zero
                          : MornyeMotion.effectsFast.duration,
                      child: _toolbar(),
                    ),
                    builder: (context, toolbar) {
                      final shown = progress.value.clamp(0.0, 1.0);
                      final dragged = 1 - _dragFraction;
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(
                            color: Colors.black.withValues(
                              alpha: shown * dragged,
                            ),
                          ),
                          Opacity(
                            opacity: _flies ? 1 : shown,
                            child: Transform(
                              transform: _flight(),
                              child: picture,
                            ),
                          ),
                          Positioned(
                            top: 0,
                            left: 0,
                            right: 0,
                            child: IgnorePointer(
                              ignoring: !_chrome || _closing,
                              child: Opacity(
                                opacity: shown * dragged,
                                child: toolbar,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Cuts a picture to [cut] of its own box.
class _PictureCut extends CustomClipper<RRect> {
  const _PictureCut(this.cut);

  final RRect cut;

  @override
  RRect getClip(Size size) => cut;

  @override
  bool shouldReclip(_PictureCut oldClipper) => cut != oldClipper.cut;
}
