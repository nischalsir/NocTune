import 'package:flutter/services.dart';

import 'audio_output_settings.dart';

/// Hands the decoder and output rate to the Android side, which reads them
/// when it next builds the native player.
class AudioOutputChannel {
  const AudioOutputChannel([
    this._channel = const MethodChannel('noctune/audio_output'),
  ]);

  final MethodChannel _channel;

  /// [skipSilence] keeps the audio at 16 bits, which skipping works on.
  Future<void> configure(
    AudioOutputSettings settings, {
    bool skipSilence = false,
  }) async {
    try {
      await _channel.invokeMethod<void>('configure', {
        'ffmpeg': settings.decoder == AudioDecoder.ffmpeg,
        'outputRate': settings.outputRateHz,
        'skipSilence': skipSilence,
      });
    } on MissingPluginException {
      // Only Android has these choices.
    }
  }

  /// Whether the phone may spatialize what plays. Heard at once.
  Future<void> setSpatialAudio(bool enabled) async {
    try {
      await _channel.invokeMethod<void>('spatialAudio', enabled);
    } on MissingPluginException {
      // Only Android has this choice.
    }
  }
}
