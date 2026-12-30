// From Mornye (lib/services/spatial_audio.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only Android is kept, and the texts are here.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tr.dart';

/// What the phone's spatial audio does with the output music plays on.
enum SpatialAudioStatus {
  systemOff('Spatial audio is off in system settings.'),
  unavailable('Not available on this device or output.'),
  stereo('Stereo music is spatialized.'),
  stereoHeadTracking(
    'Stereo music is spatialized, with head tracking available.',
  ),
  multichannelOnly(
    'Only multichannel songs (such as 5.1 or Dolby Atmos) are spatialized on '
    'this device.',
  );

  const SpatialAudioStatus(this._label);

  final String _label;
  String get label => tr(_label);

  /// Reads the facts Android gives; null means it has no spatializer.
  static SpatialAudioStatus of(Map<Object?, Object?>? facts) {
    if (facts == null || facts['available'] != true) return unavailable;
    if (facts['enabled'] == false) return systemOff;
    if (facts['stereo'] == true) {
      return facts['headTracking'] == true ? stereoHeadTracking : stereo;
    }
    return facts['multichannel'] == true ? multichannelOnly : unavailable;
  }
}

const _events = EventChannel('noctune/spatial_audio');

/// The state now, then whenever the phone reports another.
final spatialAudioStatusProvider =
    StreamProvider.autoDispose<SpatialAudioStatus>(
      (ref) => defaultTargetPlatform == TargetPlatform.android
          ? _events.receiveBroadcastStream().map(
              (facts) => SpatialAudioStatus.of(facts as Map<Object?, Object?>?),
            )
          : const Stream.empty(),
    );
