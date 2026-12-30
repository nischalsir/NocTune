// The notices are as in Mornye (lib/services/notification_service.dart and
// lib/services/outside), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's downloads and
// library.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/kept_options.dart';
import '../../core/language.dart';
import '../../core/tr.dart';
import '../extensions/extension_controller.dart';
import '../extensions/extension_models.dart';
import '../library/scan/scan_controller.dart';
import '../settings/settings_controller.dart';
import '../startup/startup_prompts.dart';

/// Where a notice leads, and what its button does there.
typedef NoticeTap = ({String page, int count, String button});

/// Tells outside the app what downloads, scans and releases come to, and
/// keeps the look of its notices and widgets.
class OutsideNotices {
  OutsideNotices(this._ref);

  static const _channel = OptionalMethodChannel('noctune/outside');
  static const _libraryNotice = 7104;

  final Ref _ref;

  /// The songs since downloads last stood still, in the order they started.
  final _run = <String, ExtensionDownloadItem>{};
  Object? _sent;
  int? _songs;
  Timer? _publish;

  void start() {
    _ref
      ..listen(
        settingsProvider.select((s) => s.outsideLook),
        (_, look) => _send('look', look.toNative()),
        fireImmediately: true,
      )
      ..listen(
        settingsProvider.select(
          (s) =>
              (s.checkForUpdates && s.outsideLook.versions, s.previewUpdates),
        ),
        (_, watch) => unawaited(_watchVersions(watch.$1, preview: watch.$2)),
        fireImmediately: true,
      )
      // Android keeps the words of the version notice.
      ..listen(keptOptionsProvider.select((kept) => kept.of(languageOption)), (
        _,
        language,
      ) {
        appLanguage = resolveLanguage(language);
        final s = _ref.read(settingsProvider);
        unawaited(
          _watchVersions(
            s.checkForUpdates && s.outsideLook.versions,
            preview: s.previewUpdates,
          ),
        );
      })
      ..listen(
        extensionControllerProvider.select((state) => state.downloadQueue),
        _queueChanged,
      )
      ..listen(scanControllerProvider, _scanChanged)
      ..onDispose(() => _publish?.cancel());
  }

  /// Calls [open] with what was tapped, now and from now on.
  void onOpened(void Function(NoticeTap tap) open) {
    Future<void> take() async {
      final values = await _send<Map<Object?, Object?>>('opened');
      if (values == null) return;
      final link = jsonDecode(values['link'] as String? ?? '{}') as Map;
      open((
        page: link['page'] as String? ?? '',
        count: link['count'] as int? ?? 0,
        button: values['button'] as String? ?? '',
      ));
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'opened') await take();
    });
    unawaited(take());
  }

  /// A version the user already heard of in the app needs no notice.
  void versionTold(String version) => _send('versionTold', version);

  Future<T?> _send<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException {
      return null;
    }
  }

  void _queueChanged(
    List<ExtensionDownloadItem>? _,
    List<ExtensionDownloadItem> queue,
  ) {
    final now = {for (final item in queue) item.uniqueKey: item};
    for (final item in queue) {
      if (item.isActive) _run.putIfAbsent(item.uniqueKey, () => item);
    }
    // What was taken off the list is no longer of the run.
    _run
      ..removeWhere((key, _) => !now.containsKey(key))
      ..updateAll((key, _) => now[key]!);
    if (_run.isEmpty) return;
    // One frame settles several changes.
    _publish ??= Timer(const Duration(milliseconds: 100), () {
      _publish = null;
      _tellRun();
    });
  }

  void _tellRun() {
    final items = _run.values.toList();
    final now = items.where((item) => item.isActive).firstOrNull;
    if (now == null) {
      _run.clear();
      _sent = null;
      _send<void>('downloadsRun');
      if (items.isEmpty) return;
      List<Map<String, String>> songs(ExtensionDownloadStatus status) => [
        for (final item in items)
          if (item.status == status) _song(item),
      ];
      _send('downloadsDone', {
        'done': songs(ExtensionDownloadStatus.completed),
        'lost': songs(ExtensionDownloadStatus.failed),
      });
      return;
    }
    final done = items.where((item) => !item.isActive).length;
    final sent = (now.uniqueKey, done, items.length);
    if (sent == _sent) return;
    _sent = sent;
    _send('downloadsRun', {
      'title': now.track.title,
      'artist': now.track.artist,
      'done': done,
      'total': items.length,
      'songs': [for (final item in items) _song(item, now: item == now)],
    });
  }

  Map<String, String> _song(ExtensionDownloadItem item, {bool now = false}) => {
    'title': item.track.title,
    'artist': item.track.artist,
    'album': item.track.album,
    'cover': item.track.coverUrl,
    'state': switch (item.status) {
      ExtensionDownloadStatus.completed => 'done',
      ExtensionDownloadStatus.failed => 'failed',
      _ => now ? 'now' : 'waiting',
    },
  };

  Future<void> _scanChanged(ScanState? before, ScanState after) async {
    final repository = _ref.read(libraryRepositoryProvider);
    if (after is ScanRunning) {
      if (before is ScanRunning) return;
      _songs = null;
      _songs = (await repository.stats()).trackCount;
      return;
    }
    final had = _songs;
    _songs = null;
    final summary = after is ScanIdle ? after.lastScan : null;
    if (had == null ||
        summary == null ||
        summary.cancelled ||
        !_ref.read(settingsProvider).outsideLook.library) {
      return;
    }
    final total = (await repository.stats()).trackCount;
    final added = total - had;
    if (added <= 0) return;
    final newest = await repository.recentlyAdded(limit: added);
    await _send('show', {
      'id': _libraryNotice,
      'channel': 'library_scan',
      'title': added == 1
          ? tr('1 more song in your Library')
          : tr('{added} more songs in your Library', {'added': added}),
      'text': tr('{total} songs indexed', {'total': total}),
      'link': jsonEncode({'kind': 'page', 'page': 'library', 'count': added}),
      'covers': {for (final track in newest) ?track.artPath}.take(10).toList(),
      'mark': 'music',
      'picture': true,
      'buttons': [
        {'id': 'play', 'title': tr('Play')},
        {'id': 'open', 'title': tr('Open')},
      ],
    });
  }

  /// Android looks for releases once a day by itself, while [on].
  Future<void> _watchVersions(bool on, {required bool preview}) async {
    final service = await _ref.read(updateServiceProvider.future);
    await _send(
      'versionCheck',
      !on || !service.isConfigured
          ? null
          : {
              'url': service.releasesUrl.toString(),
              'channel': preview ? 'preview' : 'stable',
              'installed': service.installed.label,
              'title': tr('NocTune {version} is here'),
              'text': tr('Open it to see what has changed'),
              'download': tr('Download'),
              'skip': tr('Skip this one'),
            },
    );
  }
}

final outsideNoticesProvider = Provider<OutsideNotices>(
  (ref) => OutsideNotices(ref)..start(),
);
