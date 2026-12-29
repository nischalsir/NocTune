import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_service/audio_service.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/features/playback/auto_mixer.dart';
import 'package:noctune/features/playback/playback_mapping.dart';
import 'package:noctune/third_party/mornye/automix_analysis.dart';
import 'package:noctune/third_party/mornye/automix_analyzer.dart';
import 'package:noctune/third_party/mornye/automix_options.dart';

/// A player whose clock is the test's: it is heard [delay] after it is told
/// to go somewhere.
class _Deck {
  _Deck(this._now, this.delay);
  final Duration Function() _now;
  final double delay;

  double _at = 0;
  double _since = 0;
  double _speed = 1;
  bool playing = false;

  double get _seconds => _now().inMicroseconds / 1e6;
  double get position =>
      _at + (playing ? math.max(0, _seconds - _since) * _speed : 0);

  void go(double to) {
    _at = to;
    _since = _seconds + (playing ? delay : 0);
  }

  void play() {
    playing = true;
    _since = _seconds + delay;
  }

  set speed(double value) {
    if (_seconds > _since) {
      _at = position;
      _since = _seconds;
    }
    _speed = value;
  }

  double get speed => _speed;

  MixClock get clock =>
      (position: (position * 1000).round(), time: (_seconds * 1000).round());
}

class _Host implements MixHost {
  _Host(this.now) : main = _Deck(now, 0.21)..play();

  final Duration Function() now;
  final _Deck main;
  _Deck? tail;
  bool open = false;
  int opened = 0;
  double mainGain = 1;
  double tailGain = 0;
  Duration? advancedTo;
  double? tailAtHandover;
  double? heardApart;
  final effects = <(bool, bool, bool, double)>[];

  @override
  MixPair? pair = (
    outgoing: (uri: 'file:///a', duration: const Duration(seconds: 200)),
    incoming: (uri: 'file:///b', duration: const Duration(seconds: 180)),
  );
  @override
  AutoMixOptions mixOptions = const AutoMixOptions();
  @override
  bool limitGain = false;
  @override
  double speed = 1;
  @override
  Duration get position =>
      Duration(microseconds: (main.position * 1e6).round());
  @override
  Future<MixClock?> get clock async => main.clock;
  @override
  Future<MixClock?> get tailClock async => open ? tail!.clock : null;
  @override
  Future<void> openTail(String uri, Duration position) async {
    opened++;
    open = true;
    tail = _Deck(now, 0.05)..go(position.inMicroseconds / 1e6);
  }

  @override
  void playTail() => tail!.play();
  @override
  Future<void> setTailSpeed(double factor) async => tail!.speed = factor;
  @override
  Future<void> setTailPitch(double factor) async {}
  @override
  Future<void> setTailEffect({
    required bool lowPass,
    required bool highPass,
    required bool echo,
    required double wet,
  }) async => effects.add((lowPass, highPass, echo, wet));
  @override
  Future<void> closeTail() async => open = false;
  @override
  Future<void> setGains({required double main, required double tail}) async {
    if (tail > 0) heardApart ??= (this.tail!.position - position.seconds).abs();
    mainGain = main;
    tailGain = tail;
  }

  @override
  Future<void> setRate(double rate) async => main.speed = rate;
  @override
  Future<void> advance(Duration position) async {
    tailAtHandover = tail!.position;
    advancedTo = position;
    main.go(position.seconds);
    pair = null;
  }
}

extension on Duration {
  double get seconds => inMicroseconds / 1e6;
}

/// [seconds] of clicks at [bpm], the first of them at [first].
Uint8List _clicks(double seconds, double bpm, double first) {
  const rate = 11025;
  final pcm = ByteData((seconds * rate).round() * 2);
  for (var beat = first; beat < seconds - 0.1; beat += 60 / bpm) {
    if (beat < 0) continue;
    final from = (beat * rate).round();
    for (var i = 0; i < 700; i++) {
      final sound =
          math.sin(2 * math.pi * 90 * i / rate) * math.exp(-i / 180) * 24000 +
          math.sin(2 * math.pi * 2100 * i / rate) * math.exp(-i / 60) * 6000;
      pcm.setInt16((from + i) * 2, sound.round(), Endian.little);
    }
  }
  return pcm.buffer.asUint8List();
}

class _KnownBeats extends AutoMixAnalyzer {
  _KnownBeats([this.outro, this.intro]) : super((_, _, _) async => null);
  final AutoMixBeatGrid? outro;
  final AutoMixBeatGrid? intro;

  @override
  Future<AutoMixBeatGrid?> analyze(String uri, {double offset = 0}) async =>
      uri.endsWith('a') ? outro : intro;
}

AutoMixBeatGrid _grid(double bpm, double phase) =>
    AutoMixBeatGrid(bpm: bpm, phase: phase, confidence: 0.9, firstSound: phase);

void main() {
  void run(
    AutoMixAnalyzer analyzer,
    void Function(FakeAsync async, _Host host, AutoMixer mixer) body,
  ) => fakeAsync((async) {
    final host = _Host(() => async.elapsed);
    final mixer = AutoMixer(host, analyzer, now: () => async.elapsed)
      ..watch(true);
    body(async, host, mixer);
    mixer.watch(false);
    async.flushTimers();
  });

  test('finds the tempo and the beats of a song', () {
    final grid = analyzeAutoMixPcm(_clicks(24, 124, 0.3));
    expect(grid.bpm, closeTo(124, 0.3));
    expect(grid.reliable, isTrue);
    final off = (grid.phase - 0.3) / grid.period;
    expect((off - off.round()).abs() * grid.period, lessThan(0.03));
  });

  test('without beats a song is crossfaded into the start of the next', () {
    run(_KnownBeats(), (async, host, mixer) {
      async.elapse(const Duration(seconds: 100));
      expect(host.opened, 0);

      async.elapse(const Duration(milliseconds: 95100));
      expect(mixer.isMixing, isFalse);
      expect(host.open, isTrue);
      expect(host.tailGain, 0);

      async.elapse(const Duration(milliseconds: 2800));
      expect(mixer.isMixing, isTrue);
      expect(host.advancedTo, Duration.zero);
      // The two players of the song were level when both were heard.
      expect(host.heardApart, lessThan(0.01));
      expect(host.tailAtHandover, closeTo(195, 0.4));
      expect(host.mainGain, closeTo(0.71, 0.12));
      expect(host.tailGain, closeTo(0.71, 0.12));

      async.elapse(const Duration(seconds: 4));
      expect(host.open, isFalse);
      expect((host.mainGain, host.tailGain), (1, 0));
      expect(mixer.isMixing, isFalse);
    });
  });

  test('songs with clear beats are mixed on them', () {
    const outgoing = 125.0;
    const incoming = 120.0;
    run(_KnownBeats(_grid(outgoing, 0.1), _grid(incoming, 0.4)), (
      async,
      host,
      mixer,
    ) {
      async.elapse(const Duration(milliseconds: 198900));
      expect(mixer.isMixing, isTrue);
      expect(host.main.speed, closeTo(outgoing / incoming, 0.022));
      // Where each song is in its beat.
      double beat(double position, double bpm, double first) =>
          (position - first) * bpm / 60;
      final apart =
          beat(host.tail!.position, outgoing, 176.1) -
          beat(host.main.position, incoming, 0.4);
      expect((apart - apart.round()).abs(), lessThan(0.05));

      // It goes back to its own tempo.
      async.elapse(const Duration(seconds: 12));
      expect(host.open, isFalse);
      expect(host.main.speed, 1);
      expect(mixer.isMixing, isFalse);
    });
  });

  test('a jump or a skip ends the mix at once', () {
    run(_KnownBeats(), (async, host, mixer) {
      async.elapse(const Duration(milliseconds: 197500));
      expect(mixer.isMixing, isTrue);
      mixer.interrupt();
      async.flushMicrotasks();
      expect(host.open, isFalse);
      expect((host.mainGain, host.tailGain), (1, 0));
      async.elapse(const Duration(seconds: 1));
      expect((host.mainGain, host.tailGain), (1, 0));
    });
  });

  test('a song put in between ends the preparation', () {
    run(_KnownBeats(), (async, host, mixer) {
      async.elapse(const Duration(milliseconds: 192500));
      expect(host.open, isTrue);
      host.pair = null;
      async.elapse(const Duration(seconds: 6));
      expect(host.open, isFalse);
      expect(host.advancedTo, isNull);
    });
  });

  test('a jump too close to the end leaves the song to end by itself', () {
    run(_KnownBeats(), (async, host, mixer) {
      host.main.go(193);
      async.elapse(const Duration(seconds: 6));
      expect(host.opened, 0);
      expect(host.advancedTo, isNull);
    });
  });

  test('the muffled effect is eased in on the song that ends', () {
    run(_KnownBeats(), (async, host, mixer) {
      host.mixOptions = const AutoMixOptions(effect: AutoMixEffect.muffled);
      async.elapse(const Duration(milliseconds: 199500));
      expect(host.effects.first.$4, 0);
      expect(host.effects.last, (true, false, false, 1.0));
    });
  });

  test('only the next track of an album continues it', () {
    MediaItem track(int number, {int? disc, String album = 'One'}) => MediaItem(
      id: '$number',
      title: '$number',
      album: album,
      artist: 'Someone',
      extras: {kTrackNumberExtra: number, kDiscNumberExtra: ?disc},
    );
    expect(continuesAlbum(track(3), track(4)), isTrue);
    expect(continuesAlbum(track(3), track(5)), isFalse);
    expect(continuesAlbum(track(3), track(4, album: 'Two')), isFalse);
    expect(continuesAlbum(track(9), track(1, disc: 2)), isTrue);
    expect(continuesAlbum(track(0), track(1)), isFalse);
  });
}
