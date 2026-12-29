import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/providers.dart';
import '../../third_party/mornye/automix_options.dart';
import '../../third_party/mornye/headphone_resume.dart';

/// How fast and how high music plays.
@immutable
class PlaybackTempo {
  const PlaybackTempo({this.speed = 1, this.keepPitch = true, this.pitch = 0});

  factory PlaybackTempo.fromJson(Map<String, Object?> json) => PlaybackTempo(
    speed: _within(json['speed'], minSpeed, maxSpeed, 1),
    keepPitch: json['keepPitch'] != false,
    pitch: _within(json['pitch'], -maxPitch, maxPitch, 0),
  );

  static const minSpeed = 0.5;
  static const maxSpeed = 2.0;

  /// Semitones, up or down.
  static const maxPitch = 12.0;

  final double speed;

  /// Off, the pitch follows the speed, as on a record.
  final bool keepPitch;

  /// Semitones on top of that.
  final double pitch;

  /// How many times higher than recorded music sounds.
  double get pitchFactor =>
      math.pow(2, pitch / 12).toDouble() * (keepPitch ? 1 : speed);

  bool get isNormal => this == const PlaybackTempo();

  PlaybackTempo copyWith({double? speed, bool? keepPitch, double? pitch}) =>
      PlaybackTempo(
        speed: speed ?? this.speed,
        keepPitch: keepPitch ?? this.keepPitch,
        pitch: pitch ?? this.pitch,
      );

  Map<String, Object?> toJson() => {
    'speed': speed,
    'keepPitch': keepPitch,
    'pitch': pitch,
  };

  @override
  bool operator ==(Object other) =>
      other is PlaybackTempo &&
      other.speed == speed &&
      other.keepPitch == keepPitch &&
      other.pitch == pitch;

  @override
  int get hashCode => Object.hash(speed, keepPitch, pitch);
}

double _within(Object? value, double min, double max, double otherwise) =>
    value is num && value.isFinite
    ? value.toDouble().clamp(min, max).toDouble()
    : otherwise;

/// What the player does with every song: go on by itself when the queue
/// ends, how loud to play, and at what speed and pitch.
@immutable
class PlaybackOptions {
  const PlaybackOptions({
    this.autoplay = false,
    this.autoplayLearning = true,
    this.songAnalysis = false,
    this.songAnalysisOnlyWhileCharging = true,
    this.levelVolume = false,
    this.levelByAlbum = false,
    this.levelPreampDb = 0,
    this.levelBoost = false,
    this.gainDb = 0,
    this.noDuplicates = false,
    this.queueLocked = false,
    this.autoMix = false,
    this.albumsStraight = true,
    this.mix = const AutoMixOptions(),
    this.headphoneResume = HeadphoneResume.off,
    this.tempo = const PlaybackTempo(),
  });

  factory PlaybackOptions.load(SharedPreferences prefs) => PlaybackOptions(
    autoplay: prefs.getBool(_autoplayKey) ?? false,
    autoplayLearning: prefs.getBool(_learningKey) ?? true,
    songAnalysis: prefs.getBool(_analysisKey) ?? false,
    songAnalysisOnlyWhileCharging: prefs.getBool(_chargingKey) ?? true,
    levelVolume: prefs.getBool(_levelKey) ?? false,
    levelByAlbum: prefs.getBool(_byAlbumKey) ?? false,
    levelPreampDb: _within(
      prefs.getDouble(_preampKey),
      minLevelPreamp,
      maxLevelPreamp,
      0,
    ),
    levelBoost: prefs.getBool(_boostKey) ?? false,
    gainDb: _within(prefs.getDouble(_gainKey), -maxGain, maxGain, 0),
    noDuplicates: prefs.getBool(_noDuplicatesKey) ?? false,
    queueLocked: prefs.getBool(_queueLockedKey) ?? false,
    autoMix: prefs.getBool(_autoMixKey) ?? false,
    albumsStraight: prefs.getBool(_albumsStraightKey) ?? true,
    mix: AutoMixOptions(
      durationSeconds: autoMixDurationFromJson(prefs.getInt(_mixDurationKey)),
      effect:
          AutoMixEffect.values.asNameMap()[prefs.getString(_mixEffectKey)] ??
          AutoMixEffect.auto,
      matching:
          AutoMixMatching.values.asNameMap()[prefs.getString(
            _mixMatchingKey,
          )] ??
          AutoMixMatching.standard,
      speed: autoMixSpeedFromJson(prefs.getDouble(_mixSpeedKey)),
      pitchSemitones: autoMixPitchFromJson(prefs.getDouble(_mixPitchKey)),
      echo: prefs.getBool(_mixEchoKey) ?? false,
      lowPass: prefs.getBool(_mixLowPassKey) ?? false,
    ),
    headphoneResume:
        HeadphoneResume.values.asNameMap()[prefs.getString(
          _headphoneResumeKey,
        )] ??
        HeadphoneResume.off,
    tempo: PlaybackTempo.fromJson({
      'speed': prefs.getDouble(_speedKey),
      'keepPitch': prefs.getBool(_keepPitchKey),
      'pitch': prefs.getDouble(_pitchKey),
    }),
  );

  static const _autoplayKey = 'autoplay';
  static const _learningKey = 'autoplay_learning';
  static const _analysisKey = 'song_analysis';
  static const _chargingKey = 'song_analysis_only_charging';
  static const _levelKey = 'level_volume';
  static const _byAlbumKey = 'level_by_album';
  static const _preampKey = 'level_preamp';
  static const _boostKey = 'level_boost';
  static const _gainKey = 'playback_gain';
  static const _noDuplicatesKey = 'queue_no_duplicates';
  static const _queueLockedKey = 'queue_locked';
  static const _autoMixKey = 'auto_mix';
  static const _albumsStraightKey = 'auto_mix_albums_straight';
  static const _mixDurationKey = 'auto_mix_duration';
  static const _mixEffectKey = 'auto_mix_effect';
  static const _mixMatchingKey = 'auto_mix_matching';
  static const _mixSpeedKey = 'auto_mix_speed';
  static const _mixPitchKey = 'auto_mix_pitch';
  static const _mixEchoKey = 'auto_mix_echo';
  static const _mixLowPassKey = 'auto_mix_low_pass';
  static const _headphoneResumeKey = 'headphone_resume';
  static const _speedKey = 'playback_speed';
  static const _keepPitchKey = 'playback_keep_pitch';
  static const _pitchKey = 'playback_pitch';

  /// For the backup.
  static const keys = [
    _autoplayKey,
    _learningKey,
    _analysisKey,
    _chargingKey,
    _levelKey,
    _byAlbumKey,
    _preampKey,
    _boostKey,
    _gainKey,
    _noDuplicatesKey,
    _queueLockedKey,
    _autoMixKey,
    _albumsStraightKey,
    _mixDurationKey,
    _mixEffectKey,
    _mixMatchingKey,
    _mixSpeedKey,
    _mixPitchKey,
    _mixEchoKey,
    _mixLowPassKey,
    _headphoneResumeKey,
    _speedKey,
    _keepPitchKey,
    _pitchKey,
  ];

  static const minLevelPreamp = -15.0;
  static const maxLevelPreamp = 6.0;

  /// Decibels, up or down.
  static const maxGain = 12.0;

  /// Go on with songs from the library when the queue ends.
  final bool autoplay;

  /// Let autoplay learn from what is played on and what is skipped.
  final bool autoplayLearning;

  /// Learn how the library's songs sound, for autoplay.
  final bool songAnalysis;
  final bool songAnalysisOnlyWhileCharging;

  /// Play every song at a like loudness.
  final bool levelVolume;

  /// Keep the differences between the songs of an album.
  final bool levelByAlbum;

  /// Decibels on top of the loudness songs are brought to.
  final double levelPreampDb;

  /// Turn quiet songs up as well as loud ones down.
  final bool levelBoost;

  /// Decibels louder or quieter than songs would play otherwise.
  final double gainDb;

  /// Adding a song that is still to come moves it, not queues it twice.
  final bool noDuplicates;

  /// Songs can't be dragged or swiped out of their place in the queue.
  final bool queueLocked;

  /// Blend one song into the next.
  final bool autoMix;

  /// The songs of an album follow each other without a blend.
  final bool albumsStraight;

  /// How songs are blended.
  final AutoMixOptions mix;

  /// Whether music goes on when headphones connect.
  final HeadphoneResume headphoneResume;
  final PlaybackTempo tempo;

  void save(SharedPreferences prefs) => prefs
    ..setBool(_autoplayKey, autoplay)
    ..setBool(_learningKey, autoplayLearning)
    ..setBool(_analysisKey, songAnalysis)
    ..setBool(_chargingKey, songAnalysisOnlyWhileCharging)
    ..setBool(_levelKey, levelVolume)
    ..setBool(_byAlbumKey, levelByAlbum)
    ..setDouble(_preampKey, levelPreampDb)
    ..setBool(_boostKey, levelBoost)
    ..setDouble(_gainKey, gainDb)
    ..setBool(_noDuplicatesKey, noDuplicates)
    ..setBool(_queueLockedKey, queueLocked)
    ..setBool(_autoMixKey, autoMix)
    ..setBool(_albumsStraightKey, albumsStraight)
    ..setInt(_mixDurationKey, mix.durationSeconds)
    ..setString(_mixEffectKey, mix.effect.name)
    ..setString(_mixMatchingKey, mix.matching.name)
    ..setDouble(_mixSpeedKey, mix.speed)
    ..setDouble(_mixPitchKey, mix.pitchSemitones)
    ..setBool(_mixEchoKey, mix.echo)
    ..setBool(_mixLowPassKey, mix.lowPass)
    ..setString(_headphoneResumeKey, headphoneResume.name)
    ..setDouble(_speedKey, tempo.speed)
    ..setBool(_keepPitchKey, tempo.keepPitch)
    ..setDouble(_pitchKey, tempo.pitch);

  PlaybackOptions copyWith({
    bool? autoplay,
    bool? autoplayLearning,
    bool? songAnalysis,
    bool? songAnalysisOnlyWhileCharging,
    bool? levelVolume,
    bool? levelByAlbum,
    double? levelPreampDb,
    bool? levelBoost,
    double? gainDb,
    bool? noDuplicates,
    bool? queueLocked,
    bool? autoMix,
    bool? albumsStraight,
    AutoMixOptions? mix,
    HeadphoneResume? headphoneResume,
    PlaybackTempo? tempo,
  }) => PlaybackOptions(
    autoplay: autoplay ?? this.autoplay,
    autoplayLearning: autoplayLearning ?? this.autoplayLearning,
    songAnalysis: songAnalysis ?? this.songAnalysis,
    songAnalysisOnlyWhileCharging:
        songAnalysisOnlyWhileCharging ?? this.songAnalysisOnlyWhileCharging,
    levelVolume: levelVolume ?? this.levelVolume,
    levelByAlbum: levelByAlbum ?? this.levelByAlbum,
    levelPreampDb: levelPreampDb ?? this.levelPreampDb,
    levelBoost: levelBoost ?? this.levelBoost,
    gainDb: gainDb ?? this.gainDb,
    noDuplicates: noDuplicates ?? this.noDuplicates,
    queueLocked: queueLocked ?? this.queueLocked,
    autoMix: autoMix ?? this.autoMix,
    albumsStraight: albumsStraight ?? this.albumsStraight,
    mix: mix ?? this.mix,
    headphoneResume: headphoneResume ?? this.headphoneResume,
    tempo: tempo ?? this.tempo,
  );
}

/// Holds [PlaybackOptions]. Every change is kept for the next launch and
/// given to the player straight away.
class PlaybackOptionsController extends Notifier<PlaybackOptions> {
  @override
  PlaybackOptions build() =>
      PlaybackOptions.load(ref.watch(sharedPreferencesProvider));

  void change(PlaybackOptions Function(PlaybackOptions options) change) {
    state = change(state);
    state.save(ref.read(sharedPreferencesProvider));
    ref.read(audioHandlerProvider).applyOptions(state);
  }
}

final playbackOptionsProvider =
    NotifierProvider<PlaybackOptionsController, PlaybackOptions>(
      PlaybackOptionsController.new,
    );

/// The songs that keep a speed and pitch of their own, by where they are.
class SongTempos extends Notifier<Map<String, PlaybackTempo>> {
  static const _key = 'song_tempos';

  static Map<String, PlaybackTempo> load(SharedPreferences prefs) {
    final saved = prefs.getString(_key);
    if (saved == null) return const {};
    return {
      for (final MapEntry(:key, :value)
          in (jsonDecode(saved) as Map<String, Object?>).entries)
        key: PlaybackTempo.fromJson(value! as Map<String, Object?>),
    };
  }

  @override
  Map<String, PlaybackTempo> build() =>
      load(ref.watch(sharedPreferencesProvider));

  /// Keeps [tempo] for the song at [id], or forgets its own when null.
  void set(String id, PlaybackTempo? tempo) {
    state = {
      for (final MapEntry(:key, :value) in state.entries)
        if (key != id) key: value,
      id: ?tempo,
    };
    ref.read(sharedPreferencesProvider).setString(_key, jsonEncode(state));
    ref.read(audioHandlerProvider).applySongTempos(state);
  }
}

final songTemposProvider =
    NotifierProvider<SongTempos, Map<String, PlaybackTempo>>(SongTempos.new);

/// The songs that keep a volume of their own, in decibels, by where they are.
class SongGains extends Notifier<Map<String, double>> {
  static const _key = 'song_gains';

  static Map<String, double> load(SharedPreferences prefs) {
    final saved = prefs.getString(_key);
    if (saved == null) return const {};
    return {
      for (final MapEntry(:key, :value)
          in (jsonDecode(saved) as Map<String, Object?>).entries)
        key: _within(
          value,
          -PlaybackOptions.maxGain,
          PlaybackOptions.maxGain,
          0,
        ),
    };
  }

  @override
  Map<String, double> build() => load(ref.watch(sharedPreferencesProvider));

  /// Keeps [db] for the song at [id], or forgets its own when null.
  void set(String id, double? db) {
    state = {
      for (final MapEntry(:key, :value) in state.entries)
        if (key != id) key: value,
      id: ?db,
    };
    ref.read(sharedPreferencesProvider).setString(_key, jsonEncode(state));
    ref.read(audioHandlerProvider).applySongGains(state);
  }
}

final songGainsProvider = NotifierProvider<SongGains, Map<String, double>>(
  SongGains.new,
);
