import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tr.dart';
import '../../third_party/mornye/scrobbling/lastfm_service.dart';
import '../../third_party/mornye/scrobbling/listenbrainz_service.dart';
import '../../third_party/mornye/scrobbling/scrobbler.dart';
import 'noc_audio_handler.dart';

/// The services that keep a record of what is listened to. None is told
/// anything until its account is connected in Settings.
class Scrobbling {
  Scrobbling({
    LastfmService? lastfm,
    LastfmService? librefm,
    ListenBrainzService? listenBrainz,
  }) : lastfm = lastfm ?? LastfmService(),
       librefm = librefm ?? LastfmService.librefm(),
       listenBrainz = listenBrainz ?? ListenBrainzService();

  /// Works only in a build that was given a Last.fm API key
  /// (`--dart-define=LASTFM_API_KEY=… --dart-define=LASTFM_API_SECRET=…`).
  final LastfmService lastfm;
  final LastfmService librefm;
  final ListenBrainzService listenBrainz;

  List<Scrobbler> get services => [
    if (lastfm.configured) lastfm,
    librefm,
    listenBrainz,
  ];

  /// Tells when any of the services changed.
  late final Listenable changes = Listenable.merge(services);

  void follow(NocAudioHandler handler) {
    for (final service in services) {
      service.bind(
        handler,
        replays: handler.replays,
        unknownArtist: () => tr('Unknown artist'),
      );
    }
  }
}

final scrobblingProvider = Provider<Scrobbling>((ref) {
  final scrobbling = Scrobbling();
  ref.onDispose(() {
    for (final service in scrobbling.services) {
      unawaited(service.close());
    }
  });
  return scrobbling;
});
