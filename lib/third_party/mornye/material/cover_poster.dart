// From Mornye (lib/widgets/cover_poster.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// covers come from files and Flutter's own network images, which are never
// replaced behind a painter's back.

import 'package:flutter/widgets.dart';

/// One frame per cover file for a painter. The sharp artwork can keep
/// playing the same decode without waking a blur or a row in the queue.
class CoverPoster {
  CoverPoster(
    this.provider, {
    this.configuration = ImageConfiguration.empty,
    required this.onImage,
    required this.onError,
  });

  final ImageProvider<Object> provider;
  final ImageConfiguration configuration;

  /// The receiver owns the frame. Only the initial listen can be synchronous.
  final ImageListener onImage;
  final VoidCallback onError;

  ImageStream? _stream;
  bool _done = false;

  bool get decoding => _stream != null;

  late final _listener = ImageStreamListener(
    (image, synchronous) {
      if (!decoding) {
        image.dispose();
        return;
      }
      _done = true;
      pause();
      onImage(image, synchronous);
    },
    reportErrors: false,
    onError: (_, _) {
      if (!decoding) return;
      pause();
      onError();
    },
  );

  void listen() {
    if (_done || decoding) return;
    // A cached frame can remove its listener synchronously.
    final stream = _stream = provider.resolve(configuration);
    stream.addListener(_listener);
  }

  void pause() {
    _stream?.removeListener(_listener);
    _stream = null;
  }

  void dispose() => pause();
}
