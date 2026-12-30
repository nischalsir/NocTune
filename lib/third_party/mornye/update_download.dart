// From Mornye (lib/services/update_download.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune: only
// Android's, with NocTune's release and notices, and one that was downloaded
// on an earlier day is found again.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import '../../core/app_log.dart';
import '../../core/tr.dart';
import '../../features/startup/update_service.dart';
import 'apk_downloader.dart';

enum UpdatePhase { offer, downloading, failed, ready }

/// The download of a new version. It belongs to the app, not to the prompt
/// that began it, so it goes on when that is closed.
class UpdateDownload extends ChangeNotifier {
  UpdateDownload._() {
    // The button of the notice.
    _native.setMethodCallHandler((call) async {
      if (call.method == 'stop') stop();
    });
  }

  static const _native = OptionalMethodChannel('noctune/update');
  static const _outside = OptionalMethodChannel('noctune/outside');

  /// The notice of a new version, which this one takes the place of.
  static const _notice = 7103;
  static const _megabyte = 1024 * 1024;

  static final instance = UpdateDownload._();

  // Often enough for a number that runs, however small the chunks are.
  static const _tellEvery = Duration(milliseconds: 100);

  /// Without a byte for this long, the time left is no longer true.
  static const _quietAfter = Duration(seconds: 5);

  ReleaseInfo? _info;
  UpdatePhase _phase = UpdatePhase.offer;
  int _received = 0;
  int _total = 0;
  int _kept = 0;
  String? _path;
  http.Client? _client;
  bool _stopping = false;
  Future<void>? _running;
  final _told = Stopwatch();
  final _pace = _Pace();
  Timer? _quiet;

  /// How many prompts on screen show it by themselves.
  int _watchers = 0;

  ReleaseInfo? get info => _info;
  UpdatePhase get phase => _phase;
  int get received => _received;

  /// Zero while the length is not known.
  int get total => _total;

  /// What a failed download has kept to go on from.
  int get kept => _kept;

  double? get share =>
      _total > 0 ? (_received / _total).clamp(0.0, 1.0).toDouble() : null;

  /// How long it will still take, once its pace is known.
  Duration? get left => _phase == UpdatePhase.downloading && _total > 0
      ? _pace.timeFor(_total - _received)
      : null;

  /// How far the download of [version] is.
  UpdatePhase phaseOf(AppVersion version) =>
      _info?.version == version ? _phase : UpdatePhase.offer;

  /// Looks whether [info] was downloaded on an earlier day.
  Future<void> find(ReleaseInfo info) async {
    if (info.apk == null || phaseOf(info.version) != UpdatePhase.offer) return;
    if (_phase == UpdatePhase.downloading) return;
    try {
      await ApkDownloader.clean(keep: info.version.label);
      final path = await ApkDownloader.finished(
        version: info.version.label,
        sha256: info.apk!.sha256,
      );
      if (path == null || _phase == UpdatePhase.downloading) return;
      _info = info;
      _path = path;
      _phase = UpdatePhase.ready;
      notifyListeners();
    } on Exception catch (error) {
      AppLog.instance.warning('Update', 'Could not look for a file: $error');
    }
  }

  void watch() => _watchers++;
  void unwatch() => _watchers--;

  bool get _isSeen =>
      _watchers > 0 &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  Future<void> start(ReleaseInfo info) async {
    if (_phase == UpdatePhase.downloading) return;
    if (_info?.version != info.version) _kept = 0;
    _info = info;
    _phase = UpdatePhase.downloading;
    _received = _kept;
    _total = info.apk?.size ?? 0;
    _path = null;
    notifyListeners();
    // One that was just stopped may still be closing its file.
    await _running;
    if (_phase != UpdatePhase.downloading) return;
    final run = _run(info);
    _running = run;
    await run;
  }

  /// Ends the transfer. The next one goes on from what is there.
  void stop() {
    if (_phase != UpdatePhase.downloading) return;
    _stopping = true;
    _phase = UpdatePhase.offer;
    _quiet?.cancel();
    _client?.close();
    notifyListeners();
  }

  Future<void> _run(ReleaseInfo info) async {
    _stopping = false;
    _pace.reset();
    _told
      ..reset()
      ..start();
    // Closing the client is how a transfer is stopped.
    final client = _client = http.Client();
    String? path;
    try {
      path = await _fetchApk(info, client);
    } catch (error) {
      AppLog.instance.warning('Update', 'The download ended: $error');
    } finally {
      client.close();
      _client = null;
      _quiet?.cancel();
      _told.stop();
    }
    _kept = path != null
        ? 0
        : await ApkDownloader.keptBytes(
            url: '${info.apk!.url}',
            version: info.version.label,
          );
    if (_stopping) {
      _stopping = false;
      return;
    }
    if (path != null) {
      _path = path;
      _received = _total;
    } else if (_kept > 0) {
      _received = _kept;
    }
    _phase = path != null ? UpdatePhase.ready : UpdatePhase.failed;
    notifyListeners();
    await _notify(info);
  }

  void _progressed(int received, int total) {
    if (_stopping) return;
    _received = received;
    if (total > 0) _total = total;
    _pace.add(received);
    _quiet?.cancel();
    _quiet = Timer(_quietAfter, () {
      _pace.reset();
      notifyListeners();
    });
    if (_told.elapsed < _tellEvery && received != total) return;
    _told.reset();
    notifyListeners();
  }

  Future<String?> _fetchApk(ReleaseInfo info, http.Client client) async {
    int? shown;
    void show(int received, int total) {
      final percent = total > 0 ? received * 100 ~/ total : -1;
      if (percent == shown) return;
      shown = percent;
      // Without a foreground service the download freezes when the screen
      // turns off; the notification of the run carries the progress.
      _native.invokeMethod<void>('run', {
        'title': tr('Downloading NocTune {version}', {
          'version': info.version.label,
        }),
        'text': total > 0
            ? tr('{received} of {total} MB', {
                'received': received ~/ _megabyte,
                'total': (total / _megabyte).round(),
              })
            : tr('Starting download...'),
        'percent': percent,
        'link': _link(info),
        'stop': tr('Cancel'),
      }).ignore();
    }

    final apk = info.apk!;
    show(_kept, apk.size ?? 0);
    try {
      return await ApkDownloader.downloadApk(
        url: '${apk.url}',
        version: info.version.label,
        expectedSha256: apk.sha256,
        client: client,
        onProgress: (received, total) {
          _progressed(received, total);
          if (!_stopping) show(received, total);
        },
      );
    } finally {
      await _native.invokeMethod<void>('end');
    }
  }

  static String _link(ReleaseInfo info) => jsonEncode({
    'kind': 'page',
    'page': 'update',
    'version': info.version.label,
  });

  Future<void> _clearNotice() => _outside.invokeMethod<void>('hide', _notice);

  /// Android tells how it ended, unless a prompt on screen does.
  Future<void> _notify(ReleaseInfo info) async {
    if (_isSeen) return;
    final ready = _phase == UpdatePhase.ready;
    final version = info.version.label;
    await _outside.invokeMethod<void>('show', {
      'id': _notice,
      'channel': 'app_updates',
      'title': ready ? tr('Update ready') : tr('The download stopped'),
      'text': ready
          ? tr('NocTune {version} is downloaded. Tap to install.', {
              'version': version,
            })
          : tr('Could not download the update. Try again later.'),
      'mark': 'version:$version',
      'link': _link(info),
      'buttons': [
        ready
            ? {'id': 'install', 'title': tr('Install')}
            : {'id': 'download', 'title': tr('Try again')},
      ],
    });
  }

  /// Hands what was downloaded to Android's installer.
  Future<void> install() async {
    final info = _info;
    final path = _path;
    if (info == null || path == null) return;
    await _clearNotice();
    await _native.invokeMethod<void>('install', path);
  }

  @visibleForTesting
  void debugSet(
    ReleaseInfo? info,
    UpdatePhase phase, {
    int received = 0,
    int total = 0,
    int kept = 0,
    String? path,
  }) {
    _quiet?.cancel();
    _info = info;
    _phase = phase;
    _received = received;
    _total = total;
    _kept = kept;
    _path = path;
    _running = null;
    notifyListeners();
  }
}

/// How fast bytes come in, evened out so the time left does not jump.
class _Pace {
  static const _every = Duration(milliseconds: 400);

  final _clock = Stopwatch();
  int? _last;
  double _bytesPerSecond = 0;
  int _samples = 0;

  void reset() {
    _clock
      ..reset()
      ..start();
    _last = null;
    _bytesPerSecond = 0;
    _samples = 0;
  }

  void add(int received) {
    final last = _last;
    if (last == null) {
      _last = received;
      _clock.reset();
      return;
    }
    if (_clock.elapsed < _every) return;
    final now = (received - last) / (_clock.elapsedMicroseconds / 1e6);
    _clock.reset();
    _last = received;
    _samples++;
    _bytesPerSecond += (now - _bytesPerSecond) / math.min(_samples, 6);
  }

  Duration? timeFor(int bytes) => _samples < 3 || _bytesPerSecond < 1
      ? null
      : Duration(milliseconds: (bytes / _bytesPerSecond * 1000).round());
}
