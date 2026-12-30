import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/providers.dart';

const _methods = MethodChannel('noctune/system_volume');
const _changes = EventChannel('noctune/system_volume/changes');

/// One for the whole app: another listener on the channel would silence the
/// one there was.
final Stream<double> _volumes = _changes.receiveBroadcastStream().map(
  (value) => _latest = (value as num) + 0.0,
);
double _latest = 0;
int _listeners = 0;

/// The phone's media volume from 0 to 1, as it is now and whenever it
/// changes. Only Android reports it.
Stream<double> systemVolumes() =>
    defaultTargetPlatform != TargetPlatform.android
    ? const Stream.empty()
    : Stream.multi((listener) {
        // The phone tells only the first listener how loud it is now.
        if (_listeners++ > 0) listener.add(_latest);
        final volumes = _volumes.listen(
          listener.add,
          onError: listener.addError,
        );
        listener.onCancel = () {
          _listeners--;
          return volumes.cancel();
        };
      });

final systemVolumeProvider = StreamProvider.autoDispose<double>(
  (ref) => systemVolumes(),
);

Future<void> setSystemVolume(double value) =>
    _methods.invokeMethod<void>('set', value);

/// Opens the phone's own panel for choosing where the music plays.
Future<void> showAudioOutputPicker() =>
    _methods.invokeMethod<void>('showOutputPicker');

/// How loud the app itself plays, in percent, under the phone's own volume.
/// Null while the player's volume bar sets the phone's.
class FineVolume extends Notifier<int?> {
  static const key = 'fine_volume';

  static int? load(SharedPreferences prefs) => prefs.getInt(key)?.clamp(0, 100);

  @override
  int? build() => load(ref.watch(sharedPreferencesProvider));

  Future<void> set(int? percent) async {
    state = percent?.clamp(0, 100);
    final prefs = ref.read(sharedPreferencesProvider);
    unawaited(percent == null ? prefs.remove(key) : prefs.setInt(key, state!));
    await ref.read(audioHandlerProvider).setFineVolume((state ?? 100) / 100);
  }
}

final fineVolumeProvider = NotifierProvider<FineVolume, int?>(FineVolume.new);
