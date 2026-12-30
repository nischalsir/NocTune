import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/providers.dart';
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
    this.externalPlayer = false,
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
    this.headphoneResume = HeadphoneResume.off,
    this.autoplayRandomness = 0,
    this.pauseOnMute = false,
    this.shuffleWhenEmpty = false,
    this.skipSilence = false,
    this.spatialAudio = true,
    this.musicHaptics = false,
    this.hapticsSensitivity = 0.5,
    this.hapticsStrength = 0.5,
    this.tempo = const PlaybackTempo(),
  });

  factory PlaybackOptions.load(SharedPreferences prefs) => PlaybackOptions(
    externalPlayer: prefs.getBool(_externalKey) ?? false,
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
    headphoneResume:
        HeadphoneResume.values.asNameMap()[prefs.getString(
          _headphoneResumeKey,
        )] ??
        HeadphoneResume.off,
    autoplayRandomness: _within(prefs.getDouble(_randomnessKey), 0, 1, 0),
    pauseOnMute: prefs.getBool(_pauseOnMuteKey) ?? false,
    shuffleWhenEmpty: prefs.getBool(_shuffleWhenEmptyKey) ?? false,
    skipSilence: prefs.getBool(_skipSilenceKey) ?? false,
    spatialAudio: prefs.getBool(_spatialAudioKey) ?? true,
    musicHaptics: prefs.getBool(_hapticsKey) ?? false,
    hapticsSensitivity: _within(
      prefs.getDouble(_hapticsSensitivityKey),
      0,
      1,
      0.5,
    ),
    hapticsStrength: _within(prefs.getDouble(_hapticsStrengthKey), 0, 1, 0.5),
    tempo: PlaybackTempo.fromJson({
      'speed': prefs.getDouble(_speedKey),
      'keepPitch': prefs.getBool(_keepPitchKey),
      'pitch': prefs.getDouble(_pitchKey),
    }),
  );

  static const _externalKey = 'external_player';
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
  static const _headphoneResumeKey = 'headphone_resume';
  static const _randomnessKey = 'autoplay_randomness';
  static const _pauseOnMuteKey = 'pause_on_mute';
  static const _shuffleWhenEmptyKey = 'shuffle_when_empty';
  static const _skipSilenceKey = 'skip_silence';
  static const _spatialAudioKey = 'spatial_audio';
  static const _hapticsKey = 'music_haptics';
  static const _hapticsSensitivityKey = 'music_haptics_sensitivity';
  static const _hapticsStrengthKey = 'music_haptics_strength';
  static const _speedKey = 'playback_speed';
  static const _keepPitchKey = 'playback_keep_pitch';
  static const _pitchKey = 'playback_pitch';

  /// For the backup.
  static const keys = [
    _externalKey,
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
    _headphoneResumeKey,
    _randomnessKey,
    _pauseOnMuteKey,
    _shuffleWhenEmptyKey,
    _skipSilenceKey,
    _spatialAudioKey,
    _hapticsKey,
    _hapticsSensitivityKey,
    _hapticsStrengthKey,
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

  /// Open the phone's own songs in another music app.
  final bool externalPlayer;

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

  /// Whether music goes on when headphones connect.
  final HeadphoneResume headphoneResume;

  /// How much chance picks autoplay's songs, from 0 to 1.
  final double autoplayRandomness;

  /// Pause at zero volume and play on when it is raised.
  final bool pauseOnMute;

  /// Asked to play with nothing queued, play the library shuffled.
  final bool shuffleWhenEmpty;

  /// Jump over the silent parts of songs.
  final bool skipSilence;

  /// Let the phone spatialize songs where it can.
  final bool spatialAudio;

  /// Vibrate along with the beat of songs on the phone.
  final bool musicHaptics;

  /// How faint a beat is felt, from 0 to 1.
  final double hapticsSensitivity;

  /// How strong a beat is felt, from 0 to 1.
  final double hapticsStrength;

  final PlaybackTempo tempo;

  void save(SharedPreferences prefs) => prefs
    ..setBool(_externalKey, externalPlayer)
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
    ..setString(_headphoneResumeKey, headphoneResume.name)
    ..setDouble(_randomnessKey, autoplayRandomness)
    ..setBool(_pauseOnMuteKey, pauseOnMute)
    ..setBool(_shuffleWhenEmptyKey, shuffleWhenEmpty)
    ..setBool(_skipSilenceKey, skipSilence)
    ..setBool(_spatialAudioKey, spatialAudio)
    ..setBool(_hapticsKey, musicHaptics)
    ..setDouble(_hapticsSensitivityKey, hapticsSensitivity)
    ..setDouble(_hapticsStrengthKey, hapticsStrength)
    ..setDouble(_speedKey, tempo.speed)
    ..setBool(_keepPitchKey, tempo.keepPitch)
    ..setDouble(_pitchKey, tempo.pitch);

  PlaybackOptions copyWith({
    bool? externalPlayer,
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
    HeadphoneResume? headphoneResume,
    double? autoplayRandomness,
    bool? pauseOnMute,
    bool? shuffleWhenEmpty,
    bool? skipSilence,
    bool? spatialAudio,
    bool? musicHaptics,
    double? hapticsSensitivity,
    double? hapticsStrength,
    PlaybackTempo? tempo,
  }) => PlaybackOptions(
    externalPlayer: externalPlayer ?? this.externalPlayer,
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
    headphoneResume: headphoneResume ?? this.headphoneResume,
    autoplayRandomness: autoplayRandomness ?? this.autoplayRandomness,
    pauseOnMute: pauseOnMute ?? this.pauseOnMute,
    shuffleWhenEmpty: shuffleWhenEmpty ?? this.shuffleWhenEmpty,
    skipSilence: skipSilence ?? this.skipSilence,
    spatialAudio: spatialAudio ?? this.spatialAudio,
    musicHaptics: musicHaptics ?? this.musicHaptics,
    hapticsSensitivity: hapticsSensitivity ?? this.hapticsSensitivity,
    hapticsStrength: hapticsStrength ?? this.hapticsStrength,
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
