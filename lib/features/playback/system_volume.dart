import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const _methods = MethodChannel('noctune/system_volume');
const _changes = EventChannel('noctune/system_volume/changes');

/// The phone's media volume from 0 to 1, as it is now and whenever it
/// changes. Only Android reports it.
final systemVolumeProvider = StreamProvider.autoDispose<double>(
  (ref) => defaultTargetPlatform == TargetPlatform.android
      ? _changes.receiveBroadcastStream().map((value) => (value as num) + 0.0)
      : const Stream.empty(),
);

Future<void> setSystemVolume(double value) =>
    _methods.invokeMethod<void>('set', value);

/// Opens the phone's own panel for choosing where the music plays.
Future<void> showAudioOutputPicker() =>
    _methods.invokeMethod<void>('showOutputPicker');
