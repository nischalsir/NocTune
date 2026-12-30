// From Mornye (lib/services/lock_player_feed.dart and lock_player_service.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE and COPYING. Changed for NocTune:
// it follows NocTune's player, lyrics and favourites.

import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../app/providers.dart';
import '../../core/app_log.dart';
import '../../core/kept_options.dart';
import '../../core/language.dart';
import '../../third_party/mornye/lock_player/lock_player_state.dart';
import '../../third_party/spotiflac/runtime_profile_provider.dart';
import '../lyrics/lyrics.dart';
import '../lyrics/lyrics_source.dart';
import '../lyrics/shown_lyrics.dart';
import '../playback/playback_mapping.dart';
import '../settings/settings_controller.dart';

/// Whether Android lets the player come over its lock screen. [maker] is true
/// on phones whose maker asks for a second permission that apps cannot read.
typedef LockPlayerPermission = ({bool allowed, bool maker});

/// The sung lines of [lyrics] with their words, moved by [offset]. A second
/// line in the same moment, such as a translation, is left out. Lyrics without
/// timing give none.
List<LockPlayerLine> lockPlayerLines(
  Lyrics lyrics, {
  Duration offset = Duration.zero,
}) {
  if (!lyrics.synced) return const [];
  return [
    for (final line in lyrics.lines)
      if (line.time case final time?)
        if (line.text.split('\n').first.trim() case final text
            when text.isNotEmpty)
          LockPlayerLine(
            (time + offset).inMilliseconds / 1000,
            text,
            _wordsIn(text, line.words, offset),
          ),
  ];
}

/// Where each of [words] starts in [text], or none when they do not spell it.
List<(double, int)> _wordsIn(
  String text,
  List<LyricWord> words,
  Duration offset,
) {
  final starts = <(double, int)>[];
  var from = 0;
  for (final word in words) {
    final part = word.text.trim();
    if (part.isEmpty) continue;
    final at = text.indexOf(part, from);
    if (at < 0) return const [];
    starts.add(((word.time + offset).inMilliseconds / 1000, at));
    from = at + part.length;
  }
  return starts;
}

/// Gives the player to the page over Android's lock screen, which runs in an
/// engine of its own, and does what its buttons ask. The native side decides
/// when the page shows.
class LockPlayerService {
  LockPlayerService(this._ref);

  static const _channel = OptionalMethodChannel('noctune/lock_player');

  final Ref _ref;
  late final _player = _ref.read(audioHandlerProvider);
  late final _repository = _ref.read(libraryRepositoryProvider);

  final _subscriptions = <StreamSubscription<Object?>>[];
  ProviderSubscription<Object?>? _lyrics;
  ProviderSubscription<Object?>? _offset;

  /// The song whose lyrics are followed.
  String? _lyricsOf;

  /// The covers' files of the songs on the page, by address. Empty while one
  /// is fetched, and for one that can't be.
  final _covers = <String, String>{};
  ({int position, int at, double speed})? _timeline;
  Object? _told;
  bool _loved = false;
  bool _wasOn = false;

  void start() {
    _ref
      ..listen(
        settingsProvider.select((s) => (s.lockPlayer, s.themeMode)),
        (_, _) => _configure(),
        fireImmediately: true,
      )
      ..listen(
        keptOptionsProvider.select((kept) => kept.of(languageOption)),
        (_, _) => _configure(),
      )
      ..onDispose(_rest);
  }

  Future<LockPlayerPermission> permission() async {
    final answer = await _ask<Map<Object?, Object?>>('permission');
    return (
      allowed: answer?['allowed'] == true,
      maker: answer?['maker'] == true,
    );
  }

  /// Opens Android's page where the person allows it.
  Future<void> askPermission() => _ask<void>('askPermission');

  /// Opens the phone's own page about the app.
  Future<void> openAppInfo() => _ask<void>('appInfo');

  void _configure() {
    final settings = _ref.read(settingsProvider);
    final look = settings.lockPlayer;
    // Off from the start needs no word to the native side.
    if (!look.enabled && !_wasOn) return;
    _wasOn = true;
    look.enabled ? _follow() : _rest();
    _ask<void>('look', {
      ...look.toJson(),
      'theme': settings.themeMode.name,
      'language': resolveLanguage(
        _ref.read(keptOptionsProvider).of(languageOption),
      ),
      'calm': _ref.read(lowEndDeviceProvider),
    });
  }

  void _follow() {
    if (_subscriptions.isNotEmpty) return;
    _channel.setMethodCallHandler(_called);
    _subscriptions
      ..add(
        _player.mediaItem.listen((item) {
          _followLyrics(item);
          _readLoved();
          _tell();
        }),
      )
      ..add(
        _player.playbackState.listen((state) => _tell(moved: _moved(state))),
      )
      ..add(_player.queue.listen((_) => _tell()))
      ..add(_repository.changes.listen((_) => _readLoved()));
  }

  void _rest() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    _lyrics?.close();
    _offset?.close();
    _lyrics = _offset = null;
    _lyricsOf = null;
    _covers.clear();
    _timeline = null;
    _told = null;
  }

  int? get _trackId => _player.mediaItem.value?.extras?[kTrackIdExtra] as int?;

  Future<void> _readLoved() async {
    final id = _trackId;
    final track = id == null ? null : await _repository.trackById(id);
    if (id != _trackId) return;
    _loved = track?.isFavorite ?? false;
    _tell();
  }

  /// Takes [state]'s position when it leaves the line the page follows: a
  /// seek, a pause, another tempo or a stall. True when it did.
  bool _moved(PlaybackState state) {
    final speed =
        state.playing && state.processingState == AudioProcessingState.ready
        ? state.speed
        : 0.0;
    final position = state.updatePosition.inMilliseconds;
    final at = state.updateTime.millisecondsSinceEpoch;
    final old = _timeline;
    if (old != null && old.speed == speed) {
      final expected = old.position + ((at - old.at) * speed).round();
      if ((expected - position).abs() < 250) return false;
    }
    _timeline = (position: position, at: at, speed: speed);
    return true;
  }

  /// The song [step] places from the one that plays, in the order they play.
  int? _beside(int step) {
    final order = _player.playOrder;
    final here = order.indexOf(_player.playbackState.value.queueIndex ?? -1);
    final at = here + step;
    if (here < 0 || at < 0 || at >= order.length) return null;
    return order[at] < _player.queue.value.length ? order[at] : null;
  }

  /// Gives the page the player as it is, when something it shows changed.
  void _tell({bool moved = false}) {
    if (_subscriptions.isEmpty) return;
    final item = _player.mediaItem.value;
    if (item == null) {
      if (_told == null) return;
      _told = null;
      _ask<void>('state', const LockPlayerState().toMap());
      return;
    }
    final queue = _player.queue.value;
    final [before, after] = [
      for (final step in [-1, 1])
        if (_beside(step) case final at?) queue[at] else null,
    ];
    _readCovers([item, ?after, ?before]);
    final shown = (
      _songOf(item),
      before == null ? null : _songOf(before),
      after == null ? null : _songOf(after),
      _player.playbackState.value.playing,
      _loved,
      (_trackId ?? 0) > 0,
    );
    if (!moved && shown == _told) return;
    _told = shown;
    _ask<void>(
      'state',
      LockPlayerState(
        song: shown.$1,
        previous: shown.$2,
        next: shown.$3,
        playing: shown.$4,
        position: Duration(milliseconds: _timeline?.position ?? 0),
        at: _timeline?.at ?? 0,
        speed: _timeline?.speed ?? 0,
        loved: shown.$5,
        canLove: shown.$6,
      ).toMap(),
    );
  }

  LockPlayerSong _songOf(MediaItem item) => LockPlayerSong(
    id: item.id,
    title: item.title,
    artist: item.artist ?? '',
    cover: _covers['${item.artUri}'] ?? '',
    length: item.duration ?? Duration.zero,
  );

  void _readCovers(List<MediaItem> items) {
    final wanted = {for (final item in items) '${item.artUri}': item.artUri};
    _covers.removeWhere((key, _) => !wanted.containsKey(key));
    for (final MapEntry(:key, value: address) in wanted.entries) {
      if (address == null || _covers.containsKey(key)) continue;
      _covers[key] = '';
      coverFileOf(address).then((file) {
        if (file == null || !_covers.containsKey(key)) return;
        _covers[key] = file.path;
        _tell();
      });
    }
  }

  void _followLyrics(MediaItem? item) {
    if (item?.id == _lyricsOf && item != null) return;
    _lyrics?.close();
    _offset?.close();
    _lyrics = _offset = null;
    _lyricsOf = item?.id;
    if (item == null) return;
    final track = mediaItemToTrack(item);
    final lyrics = lockScreenVersionProvider(lyricsKeyOf(track));
    final offset = lyricsTimingProvider(track.id);
    void send() {
      if (_lyricsOf != item.id) return;
      final found = _ref.read(lyrics).value;
      _ask<void>(
        'lyrics',
        LockPlayerLyrics(item.id, [
          if (found != null)
            ...lockPlayerLines(
              found,
              offset: Duration(milliseconds: -_ref.read(offset)),
            ),
        ]).toMap(),
      );
    }

    _lyrics = _ref.container.listen(lyrics, (_, _) => send());
    _offset = _ref.container.listen(offset, (_, _) => send());
    send();
  }

  /// Does what the page asks: the value is the position in milliseconds for
  /// `seek`, and -1 or 1 for `skip`, to the song the page showed there.
  Future<void> _called(MethodCall call) async {
    if (call.method != 'command' || call.arguments is! Map) return;
    final arguments = call.arguments as Map<Object?, Object?>;
    final value = (arguments['value'] as num? ?? 0).toInt();
    switch (arguments['name']) {
      case 'toggle' when _player.playbackState.value.playing:
        await _player.pause();
      case 'toggle':
        // Ends only when the music does.
        unawaited(_player.play());
      case 'next':
        unawaited(_player.skipToNext());
      case 'previous':
        unawaited(_player.skipToPrevious());
      case 'skip':
        final to = _beside(value);
        unawaited(
          to != null
              ? _player.skipToQueueItem(to)
              : value < 0
              ? _player.skipToPrevious()
              : _player.skipToNext(),
        );
      case 'seek':
        await _player.seek(Duration(milliseconds: value));
      case 'favorite':
        if (_trackId case final id? when id > 0) {
          await _repository.setFavorite(id, favorite: !_loved);
        }
    }
  }

  Future<T?> _ask<T>(String method, [Object? value]) async {
    try {
      return await _channel.invokeMethod<T>(method, value);
    } on PlatformException catch (error) {
      AppLog.instance.error('Lock screen', '$method: ${error.code}');
      return null;
    }
  }
}

/// The file of the cover at [address], fetched first when it is online.
@visibleForTesting
Future<File?> coverFileOf(Uri address) async {
  if (address.isScheme('file')) {
    final file = File.fromUri(address);
    return file.existsSync() ? file : null;
  }
  if (!address.isScheme('http') && !address.isScheme('https')) return null;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final folder = Directory(
      p.join((await getTemporaryDirectory()).path, 'lock_screen_covers'),
    )..createSync(recursive: true);
    final file = File(
      p.join(folder.path, '${md5.convert('$address'.codeUnits)}'),
    );
    if (file.existsSync()) return file;
    final response = await (await client.getUrl(address)).close();
    if (response.statusCode != HttpStatus.ok) return null;
    final part = File('${file.path}.part');
    await response.pipe(part.openWrite());
    // The last few are enough.
    final kept = folder.listSync().whereType<File>().toList()
      ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    for (final old in kept.skip(24)) {
      old.deleteSync();
    }
    return part.renameSync(file.path);
  } on Exception {
    return null;
  } finally {
    client.close(force: true);
  }
}

final lockPlayerProvider = Provider<LockPlayerService>(
  (ref) => LockPlayerService(ref)..start(),
);
