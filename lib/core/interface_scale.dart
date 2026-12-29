import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Draws the whole app larger or smaller, as if the screen had fewer or more
/// logical pixels. Where a finger is and where glass looks through stay
/// exact, as nothing in the app is a scaled picture.
class InterfaceBinding extends WidgetsFlutterBinding {
  static InterfaceBinding ensureInitialized() {
    return _instance ??= InterfaceBinding();
  }

  static InterfaceBinding? _instance;

  double get scale => _scale;
  double _scale = 1;
  set scale(double value) {
    if (_scale == value) return;
    _scale = value;
    handleMetricsChanged();
  }

  @override
  ViewConfiguration createViewConfigurationFor(RenderView renderView) {
    final own = super.createViewConfigurationFor(renderView);
    if (_scale == 1) return own;
    return ViewConfiguration(
      physicalConstraints: own.physicalConstraints,
      logicalConstraints: own.logicalConstraints / _scale,
      devicePixelRatio: own.devicePixelRatio * _scale,
    );
  }

  @override
  void handlePointerEvent(PointerEvent event) => super.handlePointerEvent(
    _scale == 1
        ? event
        : event.copyWith(
            position: event.position / _scale,
            delta: event.delta / _scale,
          ),
  );
}

/// Shows [child] at [scale] and tells it how much room it has then.
class InterfaceScale extends StatelessWidget {
  const InterfaceScale({super.key, required this.scale, required this.child});

  final double scale;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final binding = WidgetsBinding.instance;
    // Tests have a binding of their own.
    if (binding is! InterfaceBinding) return child;
    binding.scale = scale;
    return MediaQuery(
      data: scaledMediaQuery(MediaQuery.of(context), scale),
      child: child,
    );
  }
}

@visibleForTesting
MediaQueryData scaledMediaQuery(MediaQueryData data, double scale) => scale == 1
    ? data
    : data.copyWith(
        size: data.size / scale,
        devicePixelRatio: data.devicePixelRatio * scale,
        padding: data.padding / scale,
        viewPadding: data.viewPadding / scale,
        viewInsets: data.viewInsets / scale,
        systemGestureInsets: data.systemGestureInsets / scale,
      );
