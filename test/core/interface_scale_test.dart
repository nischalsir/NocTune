import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/core/interface_scale.dart';

// The app's own binding, not the test one, so these are plain tests.
void main() {
  final binding = InterfaceBinding.ensureInitialized();

  test(
    'a larger interface has less room, and touches land where they look',
    () async {
      final flutterView = binding.platformDispatcher.views.first;
      Offset? tapped;
      Size? size;
      binding.attachRootWidget(
        binding.wrapWithDefaultView(
          InterfaceScale(
            scale: 1.25,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Builder(
                builder: (context) {
                  size = MediaQuery.sizeOf(context);
                  return Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (event) => tapped = event.localPosition,
                    child: const SizedBox.expand(),
                  );
                },
              ),
            ),
          ),
        ),
      );
      binding.scheduleWarmUpFrame();
      await binding.endOfFrame;
      final root = binding.renderViews.first;
      final logical = flutterView.physicalSize / flutterView.devicePixelRatio;
      expect(size, logical / 1.25);
      expect(root.size, logical / 1.25);
      expect(
        root.configuration.devicePixelRatio,
        flutterView.devicePixelRatio * 1.25,
      );

      // A finger at (100, 50) on the unscaled screen.
      binding.handlePointerEvent(
        PointerDownEvent(
          viewId: flutterView.viewId,
          position: const Offset(100, 50),
        ),
      );
      expect(tapped, const Offset(80, 40));
    },
  );
}
