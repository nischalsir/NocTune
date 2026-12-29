// From Mornye (lib/services/rewind_music.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in the folder above. Changed for NocTune:
// two plain players, and lyrics as the app reads them.

import 'dart:async';
import 'dart:math' as math;

import 'package:audio_session/audio_session.dart';
import 'package:flutter/widgets.dart';
import 'package:just_audio/just_audio.dart';

import '../../../core/app_log.dart';
import '../../../data/models/track.dart';
import '../../../features/lyrics/lyrics.dart';
import '../../../features/playback/noc_audio_handler.dart';
import 'rewind_history.dart';

/// Which of the listener's own songs plays on each page of a Rewind.
///
/// [_pages] holds the songs that suit a page, the best first. A page without
/// any lets the song before it go on. A page with a single one names that
/// song, so it stays quiet when the Library no longer has it.
class RewindSongs {
  RewindSongs(this._pages, Map<int, Track> owned)
    : _owned = {...owned},
      _picked = List.filled(_pages.length, null) {
    // Whoever has the least to choose from picks first, so the pages play
    // different songs and none takes the one another page names.
    final order = [for (var i = 0; i < _pages.length; i++) i]
      ..sort((a, b) {
        final less = _choices(a).length - _choices(b).length;
        return less != 0 ? less : a - b;
      });
    order.forEach(_pick);
  }

  final List<List<ListeningTrack>> _pages;
  final Map<int, Track> _owned;
  final List<int?> _picked;

  int get length => _pages.length;
  bool get isEmpty => _picked.every((key) => key == null);

  List<int> _choices(int page) => [
    for (final track in _pages[page])
      if (_owned.containsKey(track.key)) track.key,
  ];

  /// The best song no other page has, or the one the fewest have.
  void _pick(int page) {
    _picked[page] = null;
    int? fewest;
    for (final key in _choices(page)) {
      final pages = _picked.where((picked) => picked == key).length;
      if (fewest != null && pages >= fewest) continue;
      fewest = pages;
      _picked[page] = key;
    }
  }

  Track? operator [](int page) {
    for (var i = math.min(page, length - 1); i >= 0; i--) {
      if (_picked[i] case final key?) return _owned[key];
      if (_pages[i].length == 1) return null;
    }
    return null;
  }

  /// [song] does not play: its pages pick another one.
  void remove(Track song) {
    _owned.remove(song.id);
    for (var i = 0; i < _picked.length; i++) {
      if (_picked[i] == song.id) _pick(i);
    }
  }
}

/// Where the lines sung most often start, which is the chorus of most songs.
/// Null for lyrics without times or without a repeated line.
Duration? chorusOf(Lyrics lyrics) {
  if (!lyrics.synced) return null;
  // What a page has time for.
  const heard = Duration(seconds: 12);
  final lines = [
    for (final line in lyrics.lines)
      if (line.time case final time? when line.text.trim().isNotEmpty)
        (
          at: time,
          words: line.text
              .toLowerCase()
              .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
              .trim(),
        ),
  ];
  final times = <String, int>{};
  for (final line in lines) {
    times[line.words] = (times[line.words] ?? 0) + 1;
  }
  var most = 0;
  Duration? start;
  for (var i = 0; i < lines.length; i++) {
    if (times[lines[i].words]! < 2) continue;
    // A line counts once and never for much: "yeah" is not a chorus.
    final score = {
      for (final line in lines.skip(i))
        if (line.at - lines[i].at < heard) line.words,
    }.fold(0, (sum, words) => sum + math.min(3, times[words]! - 1));
    if (score > most) {
      most = score;
      start = lines[i].at;
    }
  }
  return start;
}

/// The listener's own songs behind a Rewind, each with the page it belongs
/// to. It has two players of its own beside the music player, so nothing it
/// plays counts as listening or changes the queue. Music that was playing is
/// paused for it and goes on afterwards.
class RewindMusic extends ChangeNotifier {
  RewindMusic(this._handler, this._lyricsOf) {
    _subscriptions.add(
      _handler.playbackState.listen((state) {
        // Play, here or on the headphones, is for the listener's own queue.
        if (state.playing && _holding && !_taking) _step(aside: true);
      }),
    );
    unawaited(_listenToPhone());
    // Not onShow: a new Android activity comes back without it.
    _app = AppLifecycleListener(
      onStateChange: (state) {
        _away = switch (state) {
          AppLifecycleState.resumed || AppLifecycleState.inactive => false,
          _ => true,
        };
        _sync();
      },
    );
  }

  /// A call or unplugged headphones end the story's music.
  Future<void> _listenToPhone() async {
    final session = await AudioSession.instance;
    if (_left) return;
    void leave() {
      if (_holding) _step(aside: true);
    }

    _subscriptions
      ..add(session.becomingNoisyEventStream.listen((_) => leave()))
      ..add(
        session.interruptionEventStream.listen((event) {
          if (event.begin && event.type != AudioInterruptionType.duck) leave();
        }),
      );
  }

  static const _settling = Duration(milliseconds: 180);
  static const _patience = Duration(milliseconds: 900);

  final NocAudioHandler _handler;

  /// The lyrics kept on this device with a song.
  final Future<Lyrics?> Function(Track song) _lyricsOf;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  late final AppLifecycleListener _app;
  late final _voices = [for (var i = 0; i < 2; i++) _Voice(this)];

  RewindSongs? _songs;
  Track? _song;
  _Voice? _voice;
  Timer? _settle;
  int _page = 0;
  int _turn = 0;
  bool _on = false;
  bool _aside = false;
  bool _away = false;
  bool _closing = false;
  bool _left = false;

  /// The music player is paused for the story.
  bool _holding = false;
  bool _taking = false;
  bool _givesBack = false;

  /// Whether there is anything to turn on or off here.
  bool get available => !(_songs?.isEmpty ?? true);

  /// Whether the story is meant to sound.
  bool get on => _on && !_aside;

  /// The song that plays, or null while the page is quiet.
  Track? get song => _song;

  set songs(RewindSongs value) {
    _songs = value;
    if (_left) return;
    notifyListeners();
    _sync();
  }

  set page(int value) {
    _page = value;
    _sync();
  }

  set on(bool value) {
    if (_on == value && !_aside) return;
    _on = value;
    _aside = false;
    if (_left) return;
    notifyListeners();
    _sync();
    if (!value) unawaited(_giveBack());
  }

  /// The story is on its way out, or came back from a cancelled gesture.
  set closing(bool value) {
    _closing = value;
    _sync();
  }

  /// The sound goes to somebody else, until the listener wants it back.
  void _step({required bool aside}) {
    _aside = aside;
    _holding = false;
    _givesBack = false;
    if (_left) return;
    notifyListeners();
    _sync();
  }

  void _sync() {
    final quiet = !on || _away || _closing || _left;
    final song = quiet ? null : _songs?[_page];
    if (song?.id != _song?.id) _play(song);
  }

  void _play(Track? song) {
    _song = song;
    _settle?.cancel();
    _turn++;
    if (!_left) notifyListeners();
    if (song == null) {
      _voice?.fadeTo(0);
    } else if (_voices.any((voice) => voice.holds(song))) {
      unawaited(_start(song));
    } else {
      // Pages tapped through quickly make one change.
      _settle = Timer(_settling, () => unawaited(_start(song)));
    }
  }

  Future<void> _start(Track song) async {
    final turn = _turn;
    bool current() => turn == _turn && !_left;
    final last = _voice;
    final voice =
        _voices.where((voice) => voice.holds(song)).firstOrNull ??
        _voices.firstWhere((voice) => voice != last);
    // The last page's song does not wait long for a slow one.
    final patience = Timer(_patience, () {
      if (current() && last != voice) last?.fadeTo(0);
    });
    final loaded = await voice.load(song);
    patience.cancel();
    if (!current()) return;
    if (!loaded) return _failed(song);
    await _takeOver();
    if (!current()) return;
    if (last != voice) last?.fadeTo(0);
    _voice = voice..fadeTo(1);
    _prepare(voice);
  }

  void _failed(Track song) {
    _songs?.remove(song);
    if (_song?.id == song.id) _play(_songs?[_page]);
  }

  void _again(Track song) {
    if (_song?.id == song.id) _play(song);
  }

  /// Loads the next song on the other player, for a change without a wait.
  void _prepare(_Voice sounding) {
    final songs = _songs!;
    for (var i = _page + 1; i < songs.length; i++) {
      final next = songs[i];
      if (next == null || next.id == _song?.id) continue;
      unawaited(_voices.firstWhere((voice) => voice != sounding).load(next));
      return;
    }
  }

  Future<void> _takeOver() async {
    if (_holding) return;
    _taking = true;
    try {
      if (_handler.playbackState.value.playing) {
        _givesBack = true;
        await _handler.pause();
      }
      _holding = true;
    } finally {
      _taking = false;
    }
  }

  Future<void> get _silence =>
      Future.wait([for (final voice in _voices) voice.silence]);

  /// Lets the paused music go on once the story is quiet.
  Future<void> _giveBack() async {
    await _silence;
    if (!_holding || on && !_left) return;
    _holding = false;
    final givesBack = _givesBack;
    _givesBack = false;
    if (givesBack) await _handler.play();
  }

  /// The last sound fades after the story is gone.
  @override
  void dispose() {
    if (_left) return;
    _left = true;
    _app.dispose();
    _sync();
    unawaited(_end());
    super.dispose();
  }

  Future<void> _end() async {
    await _giveBack();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    for (final voice in _voices) {
      await voice.dispose();
    }
  }
}

/// One of the two players the story fades between.
class _Voice {
  _Voice(this._music);

  static const _fade = Duration(milliseconds: 800);
  static const _tick = Duration(milliseconds: 40);

  /// A song without a chorus to find starts this far in, past its opening.
  static const _start = .3;
  static const _shortest = Duration(seconds: 40);

  /// The voice comes in as the fade ends.
  static const _breath = Duration(milliseconds: 1200);

  /// As loud as a song without a volume tag of its own is played.
  static final _gain = math.pow(10, -4 / 20).toDouble();

  final RewindMusic _music;
  late final _player = _createPlayer();
  bool _created = false;
  bool _disposed = false;
  StreamSubscription<ProcessingState>? _ends;

  Track? _song;
  Future<bool> _loaded = Future.value(false);
  double _level = 0;
  double _target = 0;
  Timer? _ramp;
  Completer<void>? _silence;

  AudioPlayer _createPlayer() {
    _created = true;
    final player = AudioPlayer(handleInterruptions: false);
    _ends = player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) _ended();
    });
    return player;
  }

  /// The last page can outlast its song, which then starts again.
  void _ended() {
    final song = _song;
    if (song == null || _target == 0) return;
    // At its end it would still count as playing, and start the next one.
    unawaited(_player.pause());
    _song = null;
    _level = _target = 0;
    _ramp?.cancel();
    _ramp = null;
    _silence?.complete();
    _silence = null;
    _music._again(song);
  }

  bool holds(Track song) => _song?.id == song.id;

  /// Completes once nothing of this player is heard.
  Future<void> get silence => _silence?.future ?? Future.value();

  /// Has [song] wait at its best part. False when it cannot play.
  Future<bool> load(Track song) {
    if (holds(song)) return _loaded;
    _song = song;
    return _loaded = _loaded.then((_) async {
      if (_disposed || !identical(_song, song)) return false;
      await silence;
      try {
        await _open(song);
        return !_disposed && identical(_song, song);
      } catch (error) {
        AppLog.instance.warning('Rewind', 'A song does not play: $error');
        if (identical(_song, song)) _song = null;
        return false;
      }
    });
  }

  Future<void> _open(Track song) async {
    if (_disposed) throw StateError('The story is over');
    await _player.setVolume(0);
    final length = await _player.setAudioSource(
      AudioSource.uri(song.playbackUri),
    );
    final from = await _bestPart(song, length ?? song.duration);
    if (from > Duration.zero) await _player.seek(from);
  }

  Future<Duration> _bestPart(Track song, Duration length) async {
    if (length < _shortest) return Duration.zero;
    final lyrics = await _music._lyricsOf(song);
    final chorus = lyrics == null ? null : chorusOf(lyrics);
    if (chorus != null && length - chorus > _shortest ~/ 2) {
      return chorus > _breath ? chorus - _breath : Duration.zero;
    }
    return length * _start;
  }

  void fadeTo(double level) {
    if (_target == level || _disposed) return;
    final sounds = _target > 0 || _level > 0;
    _target = level;
    if (level > 0 && !sounds) {
      _silence = Completer();
      unawaited(_resume());
    }
    _ramp ??= Timer.periodic(_tick, (_) => _step());
  }

  Future<void> _resume() async {
    final song = _song;
    try {
      await _player.play();
    } catch (error) {
      AppLog.instance.warning('Rewind', 'A song did not start: $error');
      // One that was turned off again meanwhile is not broken.
      if (song == null || !identical(song, _song) || _target == 0) return;
      _song = null;
      _music._failed(song);
    }
  }

  void _step() {
    final by = _tick.inMicroseconds / _fade.inMicroseconds;
    _level = _level < _target
        ? math.min(_target, _level + by)
        : math.max(_target, _level - by);
    // Two songs at once sound as loud as one.
    unawaited(_player.setVolume(_gain * math.sin(_level * math.pi / 2)));
    if (_level != _target) return;
    _ramp?.cancel();
    _ramp = null;
    if (_level > 0) return;
    unawaited(_player.pause());
    _silence?.complete();
    _silence = null;
  }

  Future<void> dispose() async {
    _disposed = true;
    _song = null;
    _ramp?.cancel();
    if (!_created) return;
    unawaited(_ends?.cancel());
    await _player.dispose();
  }
}
