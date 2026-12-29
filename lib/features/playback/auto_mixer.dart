// Parts from Mornye. See lib/third_party/mornye/LICENSE. Changed for NocTune:
// the player that is on goes ahead to the next song, and a second one plays
// the end of the last.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../third_party/mornye/automix_analysis.dart';
import '../../third_party/mornye/automix_analyzer.dart';
import '../../third_party/mornye/automix_options.dart';
import '../../third_party/mornye/automix_phase_lock.dart';

typedef MixSong = ({String uri, Duration duration});

/// Two songs that follow each other.
typedef MixPair = ({MixSong outgoing, MixSong incoming});

/// Where a player is, and when that was, in milliseconds.
typedef MixClock = ({int position, int time});

/// What [AutoMixer] does with the players: the one that is on, and a second
/// one it opens for the end of a song.
abstract interface class MixHost {
  /// The song that is on and the one it is to be blended into. Null while
  /// nothing is to be blended.
  MixPair? get pair;
  AutoMixOptions get mixOptions;

  /// Whether both songs at full level can be louder than the output takes.
  bool get limitGain;

  /// How fast songs play, before any change for a mix.
  double get speed;
  Duration get position;
  Future<MixClock?> get clock;
  Future<MixClock?> get tailClock;

  /// Opens the second player with the song at [uri] from [position] on,
  /// silent and not yet playing.
  Future<void> openTail(String uri, Duration position);
  void playTail();

  /// [factor] is on top of [speed].
  Future<void> setTailSpeed(double factor);
  Future<void> setTailPitch(double factor);
  Future<void> setTailEffect({
    required bool lowPass,
    required bool highPass,
    required bool echo,
    required double wet,
  });
  Future<void> closeTail();

  /// The part of its level each player plays at.
  Future<void> setGains({required double main, required double tail});

  /// How much faster than [speed] the player that is on plays.
  Future<void> setRate(double rate);

  /// Takes the player that is on to [position] in the next song.
  Future<void> advance(Duration position);
}

class _Mix {
  _Mix(this.pair, this.options);
  final MixPair pair;
  final AutoMixOptions options;

  /// Whether the next song is on.
  bool begun = false;
}

/// Blends the end of a song into the next one, on the beat where the beats
/// of both are clear.
class AutoMixer {
  AutoMixer(this._host, this._analyzer, {Duration Function()? now})
    : _now = now ?? _stopwatch;

  static final _running = Stopwatch()..start();
  static Duration _stopwatch() => _running.elapsed;

  /// How long before a mix may begin it is worked out.
  static const _ahead = Duration(seconds: 45);

  /// How long before it begins the second player runs along, silent, to get
  /// level with the first.
  static const _lead = 4.0;

  final MixHost _host;
  final AutoMixAnalyzer _analyzer;
  final Duration Function() _now;

  Timer? _watch;
  _Mix? _mix;

  /// Songs there is nothing more to do for.
  MixPair? _settled;

  /// How long a player takes to be heard once it is told to play and once
  /// it is told to go elsewhere, in seconds. Learned from every mix.
  double _tailStart = 0.12;
  double _seekDelay = 0.15;

  bool get isMixing => _mix?.begun ?? false;

  /// Looks out for the ends of songs, or stops doing so.
  void watch(bool enabled) {
    if (enabled) {
      _watch ??= Timer.periodic(const Duration(seconds: 1), (_) => _look());
    } else {
      _watch?.cancel();
      _watch = null;
      interrupt();
    }
  }

  /// Leaves the song that is on playing by itself, at once.
  void interrupt() {
    _settled = null;
    if (_mix == null) return;
    _mix = null;
    unawaited(_reset());
  }

  Future<void> _reset() async {
    await Future.wait([
      _host.setGains(main: 1, tail: 0),
      _host.setRate(1),
      _host.closeTail(),
    ]);
  }

  void _look() {
    final pair = _host.pair;
    final mix = _mix;
    if (mix != null) {
      if (!mix.begun && (pair != mix.pair || _host.mixOptions != mix.options)) {
        interrupt();
      }
      return;
    }
    if (pair == null || pair == _settled) return;
    _settled = null;
    final options = _host.mixOptions;
    final fade = math.max(8, options.safeDurationSeconds);
    final left =
        (pair.outgoing.duration - _host.position).inMicroseconds /
        1e6 /
        _host.speed;
    if (left > fade + _ahead.inSeconds) return;
    unawaited(_run(_mix = _Mix(pair, options)));
  }

  Future<void> _run(_Mix mix) async {
    try {
      if (await _prepare(mix) case final plan?) await _blend(mix, plan);
    } on Object catch (error) {
      // A song that can't be blended just ends.
      debugPrint('AutoMix: $error');
    }
    if (!identical(_mix, mix)) return;
    _mix = null;
    _settled = mix.pair;
    await _reset();
  }

  /// Works the mix out and gets the second player level with the first.
  /// Null when there is to be no mix.
  Future<AutoMixPlan?> _prepare(_Mix mix) async {
    final (:outgoing, :incoming) = mix.pair;
    final options = mix.options;
    AutoMixBeatGrid? outro;
    AutoMixBeatGrid? intro;
    final offset = options.outroWindowOffset(
      outgoing.duration,
      AutoMixAnalyzer.windowSeconds,
    );
    if (options.effect != AutoMixEffect.crossfade) {
      outro = await _analyzer.analyzeTransition(
        outgoing.uri,
        offset: offset,
        matching: options.matching,
      );
      if (!identical(_mix, mix)) return null;
      intro = await _analyzer.analyzeTransition(
        incoming.uri,
        matching: options.matching,
      );
      if (!identical(_mix, mix)) return null;
    }
    final plan = AutoMixPlan.create(
      outgoingDuration: outgoing.duration,
      incomingDuration: incoming.duration,
      outro: outro,
      intro: intro,
      outroOffset: offset,
      options: options,
    );
    if (plan == null) return null;

    final speed = _host.speed;
    final from = plan.start - _seconds(_lead * speed);
    // Too late for this one, as after a jump close to the end.
    if (_host.position > from) return null;
    await _host.openTail(outgoing.uri, from);
    if (!await _until(mix, from - _seconds(_tailStart * speed))) return null;
    _host.playTail();
    return await _level(mix) && await _until(mix, plan.start) ? plan : null;
  }

  static Duration _seconds(double seconds) =>
      Duration(microseconds: (seconds * 1e6).round());

  /// Waits for the player that is on to be at [position]. False when the mix
  /// is off by then.
  Future<bool> _until(_Mix mix, Duration position) async {
    while (identical(_mix, mix)) {
      final left = (position - _host.position).inMicroseconds / _host.speed;
      if (left <= 0) return true;
      await Future<void>.delayed(
        Duration(microseconds: math.min(left.ceil(), 500000)),
      );
    }
    return false;
  }

  /// How far the second player is ahead of the first, in seconds of the song.
  Future<double?> _tailAhead() async {
    final (main, tail) = await (_host.clock, _host.tailClock).wait;
    if (main == null || tail == null) return null;
    final since = (tail.time - main.time) * _host.speed;
    return (tail.position - main.position - since) / 1000;
  }

  /// Two players of one song a little apart are heard as an echo, so the
  /// silent one is sped up or slowed down until they are level.
  Future<bool> _level(_Mix mix) async {
    const pulse = 0.4;
    for (var round = 0; round < 4; round++) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (!identical(_mix, mix)) return false;
      final ahead = await _tailAhead();
      if (ahead == null || !identical(_mix, mix)) return false;
      if (round == 0) {
        _tailStart = (_tailStart - ahead / _host.speed).clamp(0.0, 1.0);
      }
      if (ahead.abs() <= 0.006) return true;
      await _host.setTailSpeed(
        1 - (ahead / _host.speed / pulse).clamp(-0.4, 0.4),
      );
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (!identical(_mix, mix)) return false;
      await _host.setTailSpeed(1);
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
    if (!identical(_mix, mix)) return false;
    final ahead = await _tailAhead();
    return ahead != null && ahead.abs() < 0.03;
  }

  Future<void> _blend(_Mix mix, AutoMixPlan plan) async {
    final options = mix.options;
    final speed = _host.speed;
    mix.begun = true;
    // The second player takes the song over.
    const steps = 5;
    for (var step = 1; step <= steps; step++) {
      unawaited(_host.setGains(main: 1 - step / steps, tail: step / steps));
      await Future<void>.delayed(const Duration(milliseconds: 12));
      if (!identical(_mix, mix)) return;
    }
    if (options.effectivePitch != 0) {
      unawaited(
        _host.setTailPitch(math.pow(2, options.effectivePitch / 12).toDouble()),
      );
    }
    if (options.effectiveSpeed != 1) {
      unawaited(_host.setTailSpeed(options.effectiveSpeed));
    }

    // The first goes on to the next song: to the beat that is due by the time
    // it is heard, or to the start.
    var to = plan.incomingStart;
    if (plan.beatMatched) {
      final tail = await _host.tailClock;
      if (!identical(_mix, mix)) return;
      if (tail != null) {
        final since = Duration(milliseconds: tail.position) - plan.start;
        to += (since + _seconds(_seekDelay * speed)) * plan.rate;
        if (to < Duration.zero) to = plan.incomingStart;
      }
      unawaited(_host.setRate(plan.rate));
    }
    final began = _now();
    await _host.advance(to);

    final fade = plan.duration * (1 / (speed * options.effectiveSpeed));
    final seconds = fade.inMicroseconds / 1e6;
    final easing = plan.assisted
        ? math.max(0.1, seconds * 0.5 - 0.24)
        : math.min(1.5, seconds / 3);
    final effects = options.useLowPass || options.useEcho || plan.assisted;
    final lock = plan.beatMatched
        ? AutoMixPhaseLock(
            baseRate: plan.rate,
            period: plan.beatPeriod.inMicroseconds / 1e6,
          )
        : null;
    var tailOpen = true;
    var caughtUp = false;
    double? catchUp;
    Duration catchUpEnd = Duration.zero;
    var rate = plan.rate;
    while (identical(_mix, mix)) {
      final elapsed = _now() - began;
      final envelope = autoMixEnvelope(
        elapsed,
        plan,
        fadeDuration: fade,
        limitSummedGain: _host.limitGain,
      );
      if (envelope.complete) return;
      var wanted = envelope.rate;
      if (elapsed < fade) {
        unawaited(
          _host.setGains(main: envelope.incoming, tail: envelope.outgoing),
        );
        if (effects) {
          final t = ((elapsed.inMicroseconds / 1e6 - 0.24) / easing).clamp(
            0.0,
            1.0,
          );
          unawaited(
            _host.setTailEffect(
              lowPass: options.useLowPass,
              highPass: plan.assisted,
              echo: options.useEcho,
              wet: t * t * (3 - 2 * t),
            ),
          );
        }
        if (lock != null) {
          if (!caughtUp && elapsed >= const Duration(milliseconds: 350)) {
            // While it is hardly heard yet, all it is out by at once.
            caughtUp = true;
            final error = await _beatError(plan);
            if (!identical(_mix, mix)) return;
            if (error != null && error.abs() < lock.period * 0.45) {
              _seekDelay = (_seekDelay - error / speed).clamp(0.0, 1.0);
              if (error.abs() > 0.015) {
                catchUp = plan.rate * (error > 0 ? 0.8 : 1.2);
                catchUpEnd =
                    elapsed + _seconds(error.abs() / (0.2 * plan.rate * speed));
              }
            }
          }
          if (catchUp != null && elapsed >= catchUpEnd) catchUp = null;
          if (caughtUp &&
              catchUp == null &&
              elapsed > const Duration(milliseconds: 1200) &&
              lock.shouldMeasure(elapsed)) {
            final error = await _beatError(plan);
            if (!identical(_mix, mix)) return;
            lock.observe(elapsed, error);
          }
          wanted = catchUp ?? lock.rateAt(elapsed);
        }
      } else if (tailOpen) {
        tailOpen = false;
        unawaited(_host.setGains(main: 1, tail: 0));
        unawaited(_host.closeTail());
      } else {
        // In steps, as every change is one the output has to take in.
        wanted = 1 + ((wanted - 1) / 0.0025).round() * 0.0025;
      }
      if ((wanted - rate).abs() > 0.0005) {
        rate = wanted;
        unawaited(_host.setRate(rate));
      }
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
  }

  /// How far the next song's beat is ahead of the last one's, in its seconds.
  Future<double?> _beatError(AutoMixPlan plan) async {
    final (main, tail) = await (_host.clock, _host.tailClock).wait;
    if (main == null || tail == null) return null;
    final since = (main.time - tail.time) * _host.speed;
    final due =
        plan.incomingStart.inMicroseconds / 1e6 +
        ((tail.position + since) / 1000 - plan.start.inMicroseconds / 1e6) *
            plan.rate;
    final error = main.position / 1000 - due;
    final beat = plan.beatPeriod.inMicroseconds / 1e6 * plan.rate;
    return error - (error / beat).round() * beat;
  }
}
