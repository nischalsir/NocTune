import 'package:flutter/services.dart';

import '../../data/models/track.dart';

/// Hands [track] to another music app. False when there is none, or when only
/// NocTune can open it: a song from the internet or one kept inside the app.
Future<bool> openInOtherPlayer(Track track) async {
  final uri = Uri.tryParse(track.uri);
  final path = uri != null && uri.isScheme('file')
      ? uri.toFilePath()
      : track.uri;
  if (!path.startsWith('/')) return false;
  try {
    return await const MethodChannel('noctune/media_store')
            .invokeMethod<bool>('openElsewhere', path) ??
        false;
  } on Exception {
    return false;
  }
}
