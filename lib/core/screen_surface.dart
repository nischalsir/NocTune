import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Whether what is drawn reaches the screen. While it doesn't, with the
/// screen off or right after it came back, no picture may be made with
/// `toImageSync`: where Flutter draws with OpenGL that ends the app.
final ValueNotifier<bool> drawsOnScreen = ValueNotifier(true);

/// Keeps [drawsOnScreen] right for as long as the app runs.
void followScreenSurface() {
  if (!Platform.isAndroid) return;
  var surface = false;
  var visible = true;
  void update() => drawsOnScreen.value = surface && visible;
  const EventChannel('noctune/screen_surface')
      .receiveBroadcastStream()
      .listen((shown) {
        surface = shown == true;
        update();
      }, onError: (_) {});
  // This comes before the surface goes.
  AppLifecycleListener(
    onStateChange: (state) {
      visible =
          state == AppLifecycleState.resumed ||
          state == AppLifecycleState.inactive;
      // Until the surface says it is back.
      if (!visible) surface = false;
      update();
    },
  );
}
