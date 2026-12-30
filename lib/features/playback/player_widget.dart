// From Mornye (lib/services/player_widget_service.dart). Copyright 2026
// zarzet, LGPL-3.0-only. See lib/third_party/mornye/LICENSE. Changed for
// NocTune: covers are read by the widget itself, favourites come from the
// library, and a large widget shows the lyrics.

import 'dart:async';
import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/app_log.dart';
import '../../core/audio_format.dart';
import '../../data/repositories/library_repository.dart';
import '../../third_party/mornye/lyrics/lock_screen_lyrics.dart';
import 'noc_audio_handler.dart';
import 'playback_mapping.dart';

/// The synced lyrics of the song with [id], in the order they are sung. An
/// empty text is a break.
typedef WidgetLyrics = ({
  String id,
  List<({Duration time, String text})> lines,
});

/// What a widget large enough for lyrics shows, or null without any.
final widgetLyrics = ValueNotifier<WidgetLyrics?>(null);

/// Whether there is such a widget: lyrics are looked for only then.
final widgetWantsLyrics = ValueNotifier<bool>(false);

/// Shows what plays in the home-screen widget, and does what its buttons ask.
class PlayerWidget {
  PlayerWidget({
    required this.handler,
    required this.repository,
    MethodChannel channel = const MethodChannel('noctune/player_widget'),
    Stream<bool>? screenOn,
  }) : _channel = channel,
       _screen = screenOn;

  final NocAudioHandler handler;
  final LibraryRepository repository;
  final MethodChannel _channel;
  final Stream<bool>? _screen;

  /// As many as the largest widget lists.
  static const _nextSongs = 4;

  /// As many lines after the one being sung as the largest widget has.
  static const _nextLines = 7;

  /// Where the song stood when the widget last heard: [position] ms at the
  /// wall clock time [at], moving at [speed] (0 while it is not playing).
  /// The widget carries it on alone, so ticks along that line are not sent.
  ({int position, int at, double speed})? _timeline;
  Object? _transport;
  bool _favourite = false;
  String? _lastPayload;
  Timer? _nextLine;
  bool _screenOn = true;
  Future<void> _writes = Future.value();
  Future<void> _commands = Future.value();

  /// Call once the last queue is back: a tap on the widget may have opened
  /// the app, and is done now.
  Future<void> start() async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'installedWidgetCountChanged') return true;
      if (call.method == 'lyricsWanted') {
        widgetWantsLyrics.value = call.arguments == true;
        return true;
      }
      if (call.method != 'command') return false;
      final operation = _commands.then((_) => _run(call.arguments as String));
      _commands = operation.catchError((Object error) {
        AppLog.instance.error('Widget', error);
      });
      await operation;
      return true;
    });
    await _readFavourite();
    handler.mediaItem.listen((_) => _readFavourite());
    repository.changes.listen((_) => _readFavourite());
    handler.queue.listen((_) => _publish());
    handler.playbackState.listen(_stateChanged);
    widgetLyricLine.addListener(_publish);
    widgetLyrics.addListener(_publish);
    // Nobody reads along on a dark screen.
    (_screen ?? screenInteractive()).listen((on) {
      _screenOn = on;
      _publish();
    }, onError: (Object error) => AppLog.instance.error('Widget', error));
    await _channel.invokeMethod<void>('ready');
  }

  int? get _trackId => handler.mediaItem.value?.extras?[kTrackIdExtra] as int?;

  Future<void> _readFavourite() async {
    final id = _trackId;
    final track = id == null ? null : await repository.trackById(id);
    if (id != _trackId) return;
    _favourite = track?.isFavorite ?? false;
    _publish();
  }

  void _stateChanged(PlaybackState state) {
    final moved = _moveTimeline(state);
    final transport = (
      state.playing,
      state.shuffleMode,
      state.repeatMode,
      state.queueIndex,
    );
    if (!moved && transport == _transport) return;
    _transport = transport;
    _publish();
  }

  /// Takes [state]'s position when it leaves the line the widget follows:
  /// a seek, a pause, a new tempo or a stall. True when it did.
  bool _moveTimeline(PlaybackState state) {
    final speed =
        state.playing && state.processingState == AudioProcessingState.ready
        ? state.speed
        : 0.0;
    final position = state.updatePosition.inMilliseconds;
    final at = state.updateTime.millisecondsSinceEpoch;
    final old = _timeline;
    if (old != null && old.speed == speed) {
      final expected = old.position + ((at - old.at) * speed).round();
      if ((expected - position).abs() < 1500) return false;
    }
    _timeline = (position: position, at: at, speed: speed);
    return true;
  }

  /// The line being sung and those after it, or null for a song without
  /// synced lyrics. Has [_publish] run again when the next one starts.
  ({String now, String next})? _lyrics(MediaItem? item) {
    _nextLine?.cancel();
    _nextLine = null;
    final lyrics = widgetLyrics.value;
    if (item == null || lyrics == null || lyrics.id != item.id) return null;
    final lines = lyrics.lines;
    final timeline = _timeline;
    final speed = timeline?.speed ?? 0;
    final since = timeline == null
        ? 0
        : DateTime.now().millisecondsSinceEpoch - timeline.at;
    final position = Duration(
      milliseconds: (timeline?.position ?? 0) + (since * speed).round(),
    );
    final following = lines.indexWhere((line) => line.time > position);
    final next = following < 0 ? lines.length : following;
    if (speed > 0 && _screenOn && next < lines.length) {
      _nextLine = Timer((lines[next].time - position) * (1 / speed), _publish);
    }
    final sung = next == 0 ? '' : lines[next - 1].text;
    return (
      now: sung.isEmpty ? '♪' : sung,
      next: lines
          .skip(next)
          .map((line) => line.text)
          .where((text) => text.isNotEmpty)
          .take(_nextLines)
          .join('\n'),
    );
  }

  void _publish() {
    final item = handler.mediaItem.value;
    final state = handler.playbackState.value;
    final songs = handler.queue.value;
    final order = handler.playOrder;
    final following = [
      if (item != null)
        for (final index
            in order
                .skip(order.indexOf(state.queueIndex ?? -1) + 1)
                .take(_nextSongs))
          if (index < songs.length) songs[index],
    ];
    final timeline = item == null ? null : _timeline;
    // The line being sung takes the place of the title or of the artist.
    final line = item == null ? null : widgetLyricLine.value;
    final lyrics = _lyrics(item);
    final payload = <String, Object?>{
      'title': line != null && !line.keepTitle ? line.text : item?.title ?? '',
      'artist': line != null && line.keepTitle ? line.text : item?.artist ?? '',
      'playing': item != null && state.playing,
      'canPlay': item != null,
      'canPrevious': item != null,
      'canNext': item != null,
      'cover': item?.artUri?.toString() ?? '',
      'duration': item?.duration?.inMilliseconds ?? 0,
      'position': timeline?.position ?? 0,
      'positionAt': timeline?.at ?? 0,
      'speed': timeline?.speed ?? 0.0,
      'song': item != null,
      'lyrics': lyrics != null,
      'lyricNow': lyrics?.now ?? '',
      'lyricNext': lyrics?.next ?? '',
      'loved': _favourite,
      'shuffle': state.shuffleMode != AudioServiceShuffleMode.none,
      'repeat': state.repeatMode.name,
      'quality': item == null
          ? ''
          : qualityBadgeLabel(mediaItemToTrack(item), atmos: false) ?? '',
      'nextTitle': following.firstOrNull?.title ?? '',
      'nextArtist': following.firstOrNull?.artist ?? '',
      'next': [
        for (final song in following)
          {
            'title': song.title,
            'artist': song.artist ?? '',
            'cover': song.artUri?.toString() ?? '',
          },
      ],
    };
    final key = jsonEncode(payload);
    if (key == _lastPayload) return;
    _lastPayload = key;
    _writes = _writes
        .then((_) => _channel.invokeMethod<void>('update', payload))
        .catchError((Object error) => AppLog.instance.error('Widget', error));
  }

  Future<void> _run(String command) async {
    final state = handler.playbackState.value;
    switch (command) {
      case 'toggle' when state.playing:
        await handler.pause();
      case 'toggle' when handler.mediaItem.value != null:
        // Ends only when the music does.
        unawaited(handler.play());
      case 'next':
        unawaited(handler.skipToNext());
      case 'previous':
        unawaited(handler.skipToPrevious());
      case 'shuffle':
        await handler.setShuffleMode(
          state.shuffleMode == AudioServiceShuffleMode.none
              ? AudioServiceShuffleMode.all
              : AudioServiceShuffleMode.none,
        );
      case 'repeat':
        // The player's own order: off, all, then one.
        await handler.setRepeatMode(switch (state.repeatMode) {
          AudioServiceRepeatMode.none => AudioServiceRepeatMode.all,
          AudioServiceRepeatMode.all => AudioServiceRepeatMode.one,
          _ => AudioServiceRepeatMode.none,
        });
      case 'favorite':
        if (_trackId case final id?) {
          await repository.setFavorite(id, favorite: !_favourite);
        }
    }
  }
}
