import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../settings/settings_controller.dart';

const _channel = OptionalMethodChannel('noctune/screen');

/// Keeps the screen from timing out while [child], the lyrics, is open and
/// in front, unless that is turned off in Settings.
class LyricsScreenAwake extends ConsumerStatefulWidget {
  const LyricsScreenAwake({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<LyricsScreenAwake> createState() => _LyricsScreenAwakeState();
}

class _LyricsScreenAwakeState extends ConsumerState<LyricsScreenAwake> {
  bool _on = false;

  // Android may have made a new window meanwhile, which knows nothing of it.
  late final _lifecycle = AppLifecycleListener(
    onResume: () {
      if (_on) _channel.invokeMethod<void>('keepOn', true);
    },
  );

  void _keepOn(bool on) {
    if (on == _on) return;
    _on = on;
    _channel.invokeMethod<void>('keepOn', on);
  }

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _keepOn(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _keepOn(
      ref.watch(settingsProvider.select((s) => s.keepScreenOnLyrics)) &&
          (ModalRoute.isCurrentOf(context) ?? true),
    );
    return widget.child;
  }
}
