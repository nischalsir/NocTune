import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

const _channel = OptionalMethodChannel('noctune/screen');

/// Keeps the system's status bar out of sight over the whole app while
/// [hidden]. A swipe down from the edge shows it for a moment.
class StatusBarVisibility extends StatefulWidget {
  const StatusBarVisibility({
    super.key,
    required this.hidden,
    required this.child,
  });

  final bool hidden;
  final Widget child;

  @override
  State<StatusBarVisibility> createState() => _StatusBarVisibilityState();
}

class _StatusBarVisibilityState extends State<StatusBarVisibility> {
  // Android may have made a new window meanwhile, which has its bar again.
  late final _lifecycle = AppLifecycleListener(
    onResume: () {
      if (widget.hidden) _apply();
    },
  );

  @override
  void initState() {
    super.initState();
    _lifecycle;
    if (widget.hidden) _apply();
  }

  @override
  void didUpdateWidget(StatusBarVisibility oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hidden != widget.hidden) _apply();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _apply() {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      unawaited(
        widget.hidden
            ? SystemChrome.setEnabledSystemUIMode(
                SystemUiMode.manual,
                overlays: [SystemUiOverlay.bottom],
              )
            : SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge),
      );
    } else {
      unawaited(_channel.invokeMethod<void>('hideStatusBar', widget.hidden));
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
