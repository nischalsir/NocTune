import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/tr.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/headphone_resume.dart';
import '../../third_party/mornye/mute_pause.dart';
import '../../third_party/mornye/track_artwork_folder.dart';
import '../audio_output/audio_output_channel.dart';
import '../audio_output/audio_output_settings.dart';
import '../equalizer/equalizer_settings.dart';
import 'playback_mapping.dart';
import 'other_player.dart';
import 'playback_options.dart';
import 'playing_format.dart';
import 'queue_shuffle_order.dart';
import 'sleep_timer.dart';
import 'system_volume.dart';
import 'volume_leveller.dart';

/// What the listener does with the playing song: goes on to another, hears it
/// again from the start, or goes back to the one before.
enum ListenerMove { skip, replay, previous }

/// The playback engine. It owns the audio player and publishes its state to
/// the OS media session, so playback keeps working with the UI in the
/// background and responds to the notification, lock screen and headsets.
class NocAudioHandler extends BaseAudioHandler with SeekHandler {
  NocAudioHandler() {
    _init();
    TrackArtworkFolder.instance.addListener(_onOwnCovers);
  }

  /// Android's per-session equalizer. Attached but disabled until the user
  /// turns it on, so NocTune never colours the sound by default.
  final AndroidEqualizer androidEqualizer = AndroidEqualizer();

  /// Android's loudness enhancer, for a preamp above the file's own level.
  /// Attached but disabled, like the equalizer.
  final _loudness = AndroidLoudnessEnhancer();

  late final AudioPlayer _player = AudioPlayer(
    audioPipeline: AudioPipeline(
      androidAudioEffects: Platform.isAndroid
          ? [androidEqualizer, _loudness]
          : null,
    ),
  );

  EqualizerSettings? _equalizerSettings;

  final _audioOutput = const AudioOutputChannel();
  Future<void> _applyingOutput = Future.value();
  AudioOutputSettings _outputSettings = const AudioOutputSettings();

  /// What to do with every song, as [applyOptions] was last told.
  ValueListenable<PlaybackOptions> get options => _options;
  final _options = ValueNotifier(const PlaybackOptions());

  /// Goes on when headphones connect, as the options say.
  late final _headphones = HeadphoneResumer(
    isPlaying: () => _player.playing,
    canResume: () => queue.value.isNotEmpty || _options.value.shuffleWhenEmpty,
    pause: () => _player.pause(),
    play: () =>
        unawaited(queue.value.isEmpty ? _playLibrary() : _player.play()),
  );

  /// Pauses at zero volume, as the options say.
  late final _mute = MutePause(
    isPlaying: () => _player.playing,
    canResume: () => queue.value.isNotEmpty,
    pause: () => _player.pause(),
    play: () => unawaited(_player.play()),
  );
  DateTime? _stoppedAt;

  Map<String, PlaybackTempo> _songTempos = const {};
  Map<String, double> _songGains = const {};

  /// Knows how loud each song is, for playing them all alike.
  VolumeLeveller? leveller;

  /// The decibels added to level the playing song, on their way to what
  /// they are to be while [_levelRamp] runs.
  double _levelDb = 0;
  Timer? _levelRamp;
  double _sleepGain = 1;
  double _fineVolume = 1;
  double _boostDb = 0;

  late final SleepTimer sleepTimer = SleepTimer(
    pause: () {
      // Music that stood still already was not paused by the timer.
      if (!_player.playing) sleepTimer.played();
      return pause();
    },
    setGain: (gain) {
      _sleepGain = gain;
      unawaited(_applyVolume());
    },
    setPauseAtEnd: (enabled) =>
        unawaited(_player.setPauseAtEndOfMediaItems(enabled)),
  );

  QueueShuffleOrder _shuffleOrder = QueueShuffleOrder();

  /// The songs autoplay offered for this queue that the listener took out.
  final dismissedAutoplay = <String>{};

  /// Told of what the listener does with the playing song, just before it
  /// happens.
  void Function(ListenerMove move)? onListenerMove;

  final _errors = StreamController<String>.broadcast();

  /// Songs in a row that could not be played.
  int _failed = 0;

  /// Whether the queue is still being opened to play. Asking the player to
  /// play before a broken song was passed over would only try it again.
  bool _starting = false;

  /// How often the listener asked for a pause: one asked for while a song is
  /// opened holds once it is there.
  int _pauses = 0;

  /// Online songs that may fail in a row before the queue is given up on:
  /// without a connection none of the rest will play either.
  static const _onlineFailures = 3;

  int _asked = 0;

  /// Counts one more thing asked to be played. A song that takes a while to
  /// find is only to play if [isLatest] still says so, or it would replace
  /// one picked after it.
  int ask() => ++_asked;

  bool isLatest(int ask) => ask == _asked;

  /// Playback position, updated several times a second while playing.
  Stream<Duration> get positionStream => _player.positionStream;

  /// The position twenty times a second, for following lyrics line by line.
  /// The ordinary stream ticks five times a second, which is fine for a
  /// seek bar but makes a lyric highlight visibly late.
  Stream<Duration> get precisePositionStream => _player.createPositionStream(
    steps: 800,
    minPeriod: const Duration(milliseconds: 50),
    maxPeriod: const Duration(milliseconds: 50),
  );
  Duration get position => _player.position;

  /// The song that plays began again by itself, on repeat.
  Stream<void> get replays => _player.positionDiscontinuityStream.where(
    (jump) =>
        jump.reason == PositionDiscontinuityReason.autoAdvance &&
        jump.previousEvent.currentIndex == jump.event.currentIndex,
  );

  /// What the audio that is playing really is, read from the audio itself.
  Future<PlayingFormat?> get playingFormat async =>
      playingFormatFrom(await _player.audioFormat);

  /// Human-readable messages for tracks that failed to load or decode.
  Stream<String> get errors => _errors.stream;

  /// The Android audio session id, needed to query platform audio effects.
  int? get androidAudioSessionId => _player.androidAudioSessionId;

  /// The bands this device's equaliser has. Android only hands the player
  /// its equaliser once a first track is loaded, so this waits for that.
  Future<EqualizerBands> get equalizerBands async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('No equaliser on this platform');
    }
    final parameters = await androidEqualizer.parameters;
    return (
      minDb: parameters.minDecibels,
      maxDb: parameters.maxDecibels,
      centers: [for (final band in parameters.bands) band.centerFrequency],
    );
  }

  /// Makes the player sound as [settings] say. Called again before an
  /// earlier call has finished, the later one wins.
  Future<void> applyEqualizer(EqualizerSettings settings) async {
    if (!Platform.isAndroid) return;
    _equalizerSettings = settings;
    await _applyVolume();
    if (!settings.enabled) {
      await androidEqualizer.setEnabled(false);
      return;
    }
    final parameters = await androidEqualizer.parameters;
    if (!identical(_equalizerSettings, settings)) return;
    for (final band in parameters.bands) {
      await band.setGain(
        settings.curve
            .levelAt(band.centerFrequency)
            .clamp(parameters.minDecibels, parameters.maxDecibels)
            .toDouble(),
      );
    }
    await androidEqualizer.setEnabled(true);
  }

  /// How loud the app itself plays, from 0 to 1, under the phone's volume.
  Future<void> setFineVolume(double volume) {
    _fineVolume = volume.clamp(0.0, 1.0);
    return _applyVolume();
  }

  /// The preamp, the levelling and gain of the song, the app's own volume
  /// and the sleep timer together.
  ///
  /// Below the file's own level the player turns itself down, which is
  /// always clean. Above it there is nothing to turn up, so Android's
  /// loudness enhancer makes up the difference.
  Future<void> _applyVolume() async {
    final db = _songDb;
    final boost = math.max(db, 0.0);
    await _player.setVolume(
      math.pow(10, (db - boost) / 20).toDouble() * _fineVolume * _sleepGain,
    );
    if (!Platform.isAndroid || boost == _boostDb) return;
    _boostDb = boost;
    await _loudness.setTargetGain(boost);
    await _loudness.setEnabled(boost > 0);
  }

  /// The decibels the song that is on is played louder or quieter by.
  double get _songDb {
    final equalizer = _equalizerSettings;
    return _levelDb +
        (_songGains[mediaItem.value?.id] ?? _options.value.gainDb) +
        (equalizer != null && equalizer.enabled ? equalizer.preampDb : 0);
  }

  /// What the levelling adds to the song at [uri] as far as it is known.
  double _levelOf(String uri) {
    final options = _options.value;
    if (!options.levelVolume) return 0;
    return leveller?.gainFor(
          uri,
          byAlbum: options.levelByAlbum,
          preampDb: options.levelPreampDb,
          boost: options.levelBoost,
        ) ??
        0;
  }

  /// Plays [uri], the song that is on, as loud as it is to be: at once where
  /// it starts, [gently] where it is already heard.
  void _level(String uri, {bool gently = false}) {
    _levelRamp?.cancel();
    final from = _levelDb;
    final to = _levelOf(uri);
    if (from == to) return;
    if (!gently || !_player.playing) {
      _levelDb = to;
      unawaited(_applyVolume());
      return;
    }
    const steps = 20;
    _levelRamp = Timer.periodic(const Duration(milliseconds: 50), (timer) {
      _levelDb = from + (to - from) * math.min(timer.tick / steps, 1);
      if (timer.tick >= steps) timer.cancel();
      unawaited(_applyVolume());
    });
  }

  /// Finds out how loud the song that is on and the one after it are.
  Future<void> _learnLevels() async {
    final leveller = this.leveller;
    final uri = mediaItem.value?.id;
    if (leveller == null || uri == null || !_options.value.levelVolume) return;
    bool wanted() => _options.value.levelVolume && mediaItem.value?.id == uri;
    final nextIndex = _relativeIndex(1);
    final next = nextIndex != null && nextIndex < queue.value.length
        ? queue.value[nextIndex].id
        : null;
    await leveller.look(uri);
    if (!wanted()) return;
    _level(uri, gently: true);
    if (next != null) await leveller.look(next);
    if (!wanted()) return;
    await leveller.measureIfNeeded(uri, wanted: wanted);
    if (!wanted()) return;
    _level(uri, gently: true);
    if (next != null) await leveller.measureIfNeeded(next, wanted: wanted);
  }

  PlaybackTempo _tempoOf(String? uri) =>
      _songTempos[uri] ?? _options.value.tempo;

  Future<void> _applyTempo() async {
    final tempo = _tempoOf(mediaItem.value?.id);
    if (_player.speed != tempo.speed) await _player.setSpeed(tempo.speed);
    if (Platform.isAndroid && _player.pitch != tempo.pitchFactor) {
      await _player.setPitch(tempo.pitchFactor);
    }
  }

  /// Plays as [options] say from now on.
  Future<void> applyOptions(PlaybackOptions options) async {
    final before = _options.value;
    _options.value = options;
    if (before.headphoneResume != options.headphoneResume) {
      unawaited(
        _headphones.configure(
          options.headphoneResume,
          session: await AudioSession.instance,
        ),
      );
    }
    if (before.pauseOnMute != options.pauseOnMute) {
      _mute.follow(options.pauseOnMute ? systemVolumes() : null);
    }
    if (before.skipSilence != options.skipSilence) {
      // It works on 16-bit audio only, so a player built for more is built
      // again.
      unawaited(
        applyAudioOutput(
          _outputSettings,
          reload: _outputSettings.floatOutput,
        ).then((_) => _player.setSkipSilenceEnabled(options.skipSilence)),
      );
    }
    if (before.spatialAudio != options.spatialAudio) {
      unawaited(_audioOutput.setSpatialAudio(options.spatialAudio));
    }
    if (before.autoplay && !options.autoplay) await _dropAutoplay();
    final uri = mediaItem.value?.id;
    if (uri != null) _level(uri);
    if (before.gainDb != options.gainDb) await _applyVolume();
    if (!before.levelVolume) unawaited(_learnLevels());
    await _applyTempo();
  }

  /// The songs with a speed and pitch of their own, by where they are.
  Future<void> applySongTempos(Map<String, PlaybackTempo> tempos) {
    _songTempos = tempos;
    return _applyTempo();
  }

  /// The songs with a volume of their own, by where they are.
  Future<void> applySongGains(Map<String, double> gains) {
    _songGains = gains;
    return _applyVolume();
  }

  /// Sets the decoder and output sample rate. The native player only reads
  /// them when it is built, so with [reload] and a track loaded it is
  /// rebuilt: the queue comes back at the same track and position, playing
  /// only if it was, with the equaliser as it was. Calls run one after
  /// another, so the last choice is the one that stays.
  Future<void> applyAudioOutput(
    AudioOutputSettings settings, {
    bool reload = true,
  }) => _applyingOutput = _applyingOutput.then((_) async {
    _outputSettings = settings;
    await _audioOutput.configure(
      settings,
      skipSilence: _options.value.skipSilence,
    );
    if (reload) await _rebuildPlayer();
  });

  /// Runs [work], which changes the file of the song at [id], while the
  /// player doesn't have that file open. The music goes on after it from
  /// where it was.
  Future<void> whileLettingGo(String id, Future<void> Function() work) {
    final done = Completer<void>();
    _applyingOutput = _applyingOutput.then((_) async {
      try {
        final index = _player.currentIndex;
        final open = [index, if (index != null) _relativeIndex(1)];
        final items = queue.value;
        final held = open.any(
          (at) => at != null && at < items.length && items[at].id == id,
        );
        if (held) {
          await _rebuildPlayer(meanwhile: work);
        } else {
          await work();
        }
        done.complete();
      } catch (error, stack) {
        done.completeError(error, stack);
      }
    });
    return done.future;
  }

  /// Shows [track] as it is described now wherever it is in the queue.
  void describeAgain(Track track) {
    final fresh = mediaItemFromTrack(track);
    MediaItem renewed(MediaItem item) => item.id != fresh.id
        ? item
        : markAutoplay(
            fresh.copyWith(duration: item.duration),
            autoplay: isAutoplay(item),
          );
    if (!queue.value.any((item) => item.id == fresh.id)) return;
    queue.add([for (final item in queue.value) renewed(item)]);
    if (mediaItem.value case final item? when item.id == fresh.id) {
      _show(renewed(item));
    }
  }

  /// Has the songs of the queue whose files were moved play from where they
  /// are now. [moved] has them by the id they had.
  Future<void> followMoved(Map<String, Track> moved) =>
      _applyingOutput = _applyingOutput.then((_) async {
        if (!queue.value.any((item) => moved.containsKey(item.id))) return;
        MediaItem renewed(MediaItem item) => switch (moved[item.id]) {
          final track? => markAutoplay(
            mediaItemFromTrack(track).copyWith(duration: item.duration),
            autoplay: isAutoplay(item),
          ),
          null => item,
        };
        queue.add([for (final item in queue.value) renewed(item)]);
        if (mediaItem.value case final item?) _show(renewed(item));
        await _rebuildPlayer();
      });

  Future<void> _rebuildPlayer({Future<void> Function()? meanwhile}) async {
    final items = queue.value;
    final index = _player.currentIndex;
    if (items.isEmpty || index == null) return meanwhile?.call();
    final position = _player.position;
    final wasPlaying = _player.playing;
    await _player.stop();
    Object? failure;
    StackTrace? trace;
    try {
      await meanwhile?.call();
    } catch (error, stack) {
      (failure, trace) = (error, stack);
    }
    await _open(items, index: index, position: position);
    final equalizer = _equalizerSettings;
    if (equalizer != null) await applyEqualizer(equalizer);
    if (sleepTimer.state.value.endOfSong) {
      await _player.setPauseAtEndOfMediaItems(true);
    }
    if (wasPlaying) unawaited(_player.play());
    if (failure != null) Error.throwWithStackTrace(failure, trace!);
  }

  Future<void> _init() async {
    // Declares this as a music app: other audio is paused while we play, and
    // just_audio then pauses or ducks for calls, alarms and unplugged headphones.
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());

    session.becomingNoisyEventStream.listen((_) {
      // The player may have paused for it already.
      final stoppedAt = _stoppedAt;
      if (_player.playing ||
          stoppedAt != null &&
              DateTime.now().difference(stoppedAt) <
                  const Duration(milliseconds: 500)) {
        _headphones.noisyPause();
      }
    });

    _player.playbackEventStream.listen((_) => _broadcastState());
    _player.playingStream.listen((playing) {
      _broadcastState();
      _stoppedAt = playing ? null : DateTime.now();
      if (playing) {
        sleepTimer.played();
        _headphones.cancel();
        _mute.playbackStarted();
      }
      if (!playing) unawaited(_restAfterSong());
    });
    mediaItem.map((item) => item?.id).distinct().listen((uri) {
      if (uri == null) return;
      _level(uri);
      if (_songGains.isNotEmpty) unawaited(_applyVolume());
      unawaited(_learnLevels());
      unawaited(_applyTempo());
    });
    _player.loopModeStream.listen((_) => _broadcastState());
    _player.shuffleModeEnabledStream.listen((_) => _broadcastState());
    _player.currentIndexStream.listen(_onIndexChanged);
    _player.durationStream.listen(_onDurationChanged);
    _player.processingStateStream.listen(_onProcessingState);
    _player.errorStream.listen(_onError);
  }

  void _broadcastState() {
    playbackState.add(
      buildPlaybackState(
        playing: _player.playing,
        processingState: _player.processingState,
        position: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        queueIndex: _player.currentIndex,
        loopMode: _player.loopMode,
        shuffleEnabled: _player.shuffleModeEnabled,
      ),
    );
  }

  /// Tells of [item] as the playing song, with the listener's own cover for
  /// it where there is one.
  void _show(MediaItem item) {
    final song = withOwnCover(item, null);
    final covers = TrackArtworkFolder.instance;
    final (id, title) = (song.id, song.title);
    final (artist, album) = (song.artist ?? '', song.album ?? '');
    final ready = covers.ready(id, title, artist, album);
    mediaItem.add(withOwnCover(song, ready));
    if (ready != null) return;
    covers.resolve(id, title, artist, album)?.then((cover) {
      final current = mediaItem.value;
      if (cover == null || current == null || current.id != id) return;
      mediaItem.add(withOwnCover(withOwnCover(current, null), cover));
    });
  }

  void _onOwnCovers() {
    if (mediaItem.value case final item?) _show(item);
  }

  void _onIndexChanged(int? index) {
    final items = queue.value;
    if (index == null || index >= items.length) return;
    var item = items[index];
    final liveDuration = _player.duration;
    if ((item.duration == null || item.duration == Duration.zero) &&
        liveDuration != null &&
        liveDuration > Duration.zero) {
      item = item.copyWith(duration: liveDuration);
      final updated = [...items];
      updated[index] = item;
      queue.add(updated);
    }
    _show(item);
  }

  // Some files carry no duration in their tags; once the decoder knows the
  // real length, pass it on so the lock screen scrubber is accurate.
  void _onDurationChanged(Duration? duration) {
    final current = mediaItem.value;
    if (duration == null ||
        duration <= Duration.zero ||
        current == null ||
        current.duration == duration) {
      return;
    }
    final updatedItem = current.copyWith(duration: duration);
    _show(updatedItem);
    final idx = _player.currentIndex;
    final items = queue.value;
    if (idx != null && idx >= 0 && idx < items.length) {
      final updatedQueue = [...items];
      updatedQueue[idx] = items[idx].copyWith(duration: duration);
      queue.add(updatedQueue);
    }
  }

  // Reaching the end of the queue with repeat off: rest at the start of the
  // queue, paused, so Play starts it again.
  Future<void> _onProcessingState(ProcessingState state) async {
    if (state == ProcessingState.ready) {
      _failed = 0;
      _starting = false;
    }
    if (state != ProcessingState.completed) return;
    sleepTimer.songEnded();
    await _player.pause();
    final order = _player.effectiveIndices;
    if (order.isNotEmpty) {
      await _player.seek(Duration.zero, index: order.first);
    }
  }

  /// The player has stopped where the song ended, as the sleep timer asked:
  /// the song that comes next waits at its start.
  Future<void> _restAfterSong() async {
    final duration = _player.duration;
    if (!sleepTimer.state.value.endOfSong ||
        duration == null ||
        _player.processingState == ProcessingState.completed ||
        duration - _player.position > const Duration(seconds: 1)) {
      return;
    }
    sleepTimer.songEnded();
    final next = _player.loopMode == LoopMode.one
        ? _player.currentIndex
        : _relativeIndex(1);
    if (next != null) await _player.seek(Duration.zero, index: next);
  }

  Future<void> _onError(PlayerException error) async {
    final index = error.index;
    final items = queue.value;
    final item = index != null && index < items.length ? items[index] : null;
    final title = item?.title ?? tr('This track');
    final online = item != null && item.id.startsWith('http');
    _errors.add(
      online
          ? tr(
              "{title} can't be played right now. Check your internet "
              'connection or try another song.',
              {'title': title},
            )
          : tr(
              "{title} can't be played. The file may be corrupt or use a format "
              "this device doesn't support.",
              {'title': title},
            ),
    );
    // Move past the bad file rather than stalling the queue, unless nothing
    // in it plays.
    _failed++;
    final asked = _asked;
    // The player puts itself to rest after a failure, and until it has it
    // would tell of the same one again for the song moved to.
    if (_player.playbackEvent.errorCode != null) {
      await _player.playbackEventStream.firstWhere(
        (event) => event.errorCode == null,
      );
    }
    if (!isLatest(asked)) return;
    final next = _relativeIndex(1);
    if (next != null &&
        next != index &&
        _failed < (online ? _onlineFailures : items.length)) {
      await _player.seek(Duration.zero, index: next);
      if (_starting) await _player.play();
    } else {
      _starting = false;
      await _player.pause();
    }
  }

  int? _relativeIndex(int offset) => relativeQueueIndex(
    playOrder: _player.effectiveIndices,
    currentIndex: _player.currentIndex,
    offset: offset,
    wrap: _player.loopMode != LoopMode.off,
  );

  AudioSource _sourceFor(MediaItem item) =>
      AudioSource.uri(Uri.parse(item.id), tag: item);

  // ---- Queue ----

  /// Counts the queues there have been, so a new one can be told from songs
  /// added to the last.
  int queueGeneration = 0;

  /// Whether the queue is the one of the last session.
  bool resumesSession = false;

  /// Replaces the queue with [tracks] and starts playing at [initialIndex].
  Future<void> playTracks(List<Track> tracks, {int initialIndex = 0}) async {
    if (tracks.isEmpty) return;
    if (_options.value.externalPlayer &&
        await openInOtherPlayer(tracks[initialIndex])) {
      return;
    }
    _starting = true;
    resumesSession = false;
    final pauses = _pauses;
    if (await _load(tracks, index: initialIndex)) await _playUnless(pauses);
  }

  /// Replaces the queue with [tracks], cued at [index] and [position] but
  /// not playing. Used to bring back the previous session at launch.
  Future<void> loadTracks(
    List<Track> tracks, {
    int index = 0,
    Duration position = Duration.zero,
  }) async {
    if (tracks.isEmpty) return;
    _starting = false;
    resumesSession = true;
    await _load(tracks, index: index, position: position);
  }

  Future<bool> _load(
    List<Track> tracks, {
    required int index,
    Duration position = Duration.zero,
  }) {
    ask();
    final items = tracks.map(mediaItemFromTrack).toList();
    dismissedAutoplay.clear();
    queueGeneration++;
    queue.add(items);
    _show(items[index]);
    _failed = 0;
    return _open(items, index: index, position: position);
  }

  /// Hands [items] to the player at [index]. Whether that song opened.
  Future<bool> _open(
    List<MediaItem> items, {
    required int index,
    Duration position = Duration.zero,
  }) async {
    try {
      await _player.setAudioSources(
        items.map(_sourceFor).toList(),
        initialIndex: index,
        initialPosition: position,
        shuffleOrder: _shuffleOrder = QueueShuffleOrder(),
      );
      return true;
    } on PlayerException {
      // [_onError] says so and moves past it.
      return false;
    } on PlayerInterruptedException {
      // It was given something else before it had opened these.
      return false;
    }
  }

  /// Goes to the start of the song at [index]. The player takes no seek while
  /// it opens the first song, so the queue is then opened there instead.
  Future<void> _goTo(int index) async {
    if (_player.processingState != ProcessingState.loading) {
      return _player.seek(Duration.zero, index: index);
    }
    final items = queue.value;
    _show(items[index]);
    await _open(items, index: index);
  }

  /// The songs autoplay put in the queue that are still to come.
  List<int> _comingAutoplay() {
    final order = _player.effectiveIndices;
    final at = order.indexOf(_player.currentIndex ?? -1);
    return [
      if (at >= 0)
        for (final index in order.skip(at + 1))
          if (index < queue.value.length && isAutoplay(queue.value[index]))
            index,
    ];
  }

  /// Puts [tracks] after everything in the queue, as autoplay's.
  Future<void> addAutoplay(List<Track> tracks) async {
    final items = [
      for (final track in tracks) markAutoplay(mediaItemFromTrack(track)),
    ];
    queue.add([...queue.value, ...items]);
    await _player.addAudioSources(items.map(_sourceFor).toList());
  }

  Future<void> _dropAutoplay() async {
    final coming = _comingAutoplay();
    if (coming.isNotEmpty) await _removeAt(coming);
  }

  /// With No duplicates on, takes the songs to come that [items] are out of
  /// the queue, so adding them moves them. The song that is on and those
  /// before it stay. Resolves to where the song that is on is then.
  Future<int?> _makeWay(List<MediaItem> items) async {
    final current = _player.currentIndex;
    if (!_options.value.noDuplicates || current == null) return current;
    final going = comingUp(
      {for (final item in items) item.id},
      queue: queue.value,
      playOrder: _player.effectiveIndices,
      currentIndex: current,
    );
    if (going.isEmpty) return current;
    await _removeAt(going);
    // Shuffled, songs to come can stand before the one that is on.
    return current - going.where((index) => index < current).length;
  }

  /// Adds after the songs that were chosen, and before autoplay's.
  @override
  Future<void> addQueueItem(MediaItem mediaItem) async {
    await _makeWay([mediaItem]);
    final coming = _comingAutoplay();
    if (coming.isNotEmpty) {
      return insertQueueItem(coming.reduce(math.min), mediaItem);
    }
    queue.add([...queue.value, mediaItem]);
    await _player.addAudioSource(_sourceFor(mediaItem));
  }

  @override
  Future<void> insertQueueItem(int index, MediaItem mediaItem) async {
    queue.add([...queue.value]..insert(index, mediaItem));
    await _player.insertAudioSource(index, _sourceFor(mediaItem));
  }

  /// Queues [track] to play straight after the current one.
  Future<void> playNext(Track track) async {
    final item = mediaItemFromTrack(track);
    final current = await _makeWay([item]);
    if (current == null) return addQueueItem(item);
    _shuffleOrder.follow = current;
    return insertQueueItem(current + 1, item);
  }

  /// Queues [tracks] after the current one, in their order.
  Future<void> playAllNext(List<Track> tracks) async {
    if (_player.currentIndex == null) {
      for (final track in tracks) {
        await addQueueItem(mediaItemFromTrack(track));
      }
      return;
    }
    for (final track in tracks.reversed) {
      await playNext(track);
    }
  }

  @override
  Future<void> removeQueueItemAt(int index) async {
    final items = [...queue.value];
    final gone = items.removeAt(index);
    if (isAutoplay(gone)) dismissedAutoplay.add(gone.id);
    queue.add(items);
    await _player.removeAudioSourceAt(index);
    // Removing the last track leaves nothing to show as "now playing".
    if (items.isEmpty) {
      mediaItem.add(null);
      await stop();
    }
  }

  /// Takes the entries at [indexes] out of the queue.
  Future<void> removeQueueItemsAt(List<int> indexes) {
    for (final index in indexes) {
      final item = queue.value[index];
      if (isAutoplay(item)) dismissedAutoplay.add(item.id);
    }
    return _removeAt(indexes);
  }

  Future<void> _removeAt(List<int> indexes) async {
    final gone = [...indexes]..sort();
    final going = gone.toSet();
    queue.add([
      for (final (index, item) in queue.value.indexed)
        if (!going.contains(index)) item,
    ]);
    // Last to first, neighbours together, so the places left stay right.
    for (var end = gone.length; end > 0;) {
      var start = end - 1;
      while (start > 0 && gone[start - 1] == gone[start] - 1) {
        start--;
      }
      await _player.removeAudioSourceRange(gone[start], gone[end - 1] + 1);
      end = start;
    }
  }

  /// Takes every entry for [track] out of the queue, for when its file has
  /// been deleted.
  Future<void> removeTrack(Track track) async {
    final id = mediaItemFromTrack(track).id;
    for (var index = queue.value.length - 1; index >= 0; index--) {
      if (queue.value[index].id == id) await removeQueueItemAt(index);
    }
  }

  /// Stops playback and empties the queue, which also dismisses the
  /// mini-player. Used when the user swipes the player away.
  Future<void> clearQueue() async {
    ask();
    queue.add(const []);
    mediaItem.add(null);
    await _player.clearAudioSources();
    await stop();
  }

  /// The places in the queue in the order they play, shuffled or not.
  List<int> get playOrder => _player.effectiveIndices;

  /// Moves a queue entry from [from] to [to]. One of autoplay's counts as
  /// chosen from then on.
  Future<void> moveQueueItem(int from, int to) async {
    final items = [...queue.value];
    items.insert(to, markAutoplay(items.removeAt(from), autoplay: false));
    queue.add(items);
    await _player.moveAudioSource(from, to);
  }

  /// Moves the song that plays [from]th so that it plays [to]th, whatever
  /// order the queue plays in. Shuffled, only its turn changes: the queue
  /// itself keeps its order for when shuffle is turned off.
  Future<void> moveInPlayOrder(int from, int to) async {
    if (!_player.shuffleModeEnabled) return moveQueueItem(from, to);
    final index = playOrder[from];
    final items = [...queue.value];
    items[index] = markAutoplay(items[index], autoplay: false);
    _shuffleOrder.place = to;
    final moved = _player.moveAudioSource(index, index);
    queue.add(items);
    await moved;
  }

  /// Takes the song that plays [at]th out of the queue. Calling the result
  /// puts it back.
  Future<void> Function() takeOutOfPlayOrder(int at) {
    final index = playOrder[at];
    final item = queue.value[index];
    unawaited(removeQueueItemAt(index));
    return () async {
      dismissedAutoplay.remove(item.id);
      if (_player.shuffleModeEnabled) _shuffleOrder.place = at;
      await insertQueueItem(math.min(index, queue.value.length), item);
    };
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    onListenerMove?.call(ListenerMove.skip);
    final pauses = _pauses;
    await _goTo(index);
    await _playUnless(pauses);
  }

  // ---- Transport ----

  /// Plays, unless a pause was asked for since there were [pauses].
  Future<void> _playUnless(int pauses) async {
    if (pauses != _pauses) return;
    _mute.manualPlaybackRequested();
    // The player answers only when the music pauses or ends, and what follows
    // a start, such as turning shuffle on, is not to wait for that.
    unawaited(_player.play());
  }

  /// Plays the library shuffled, where that is known how.
  Future<void> Function()? shuffleLibrary;

  Future<void> _playLibrary() async => shuffleLibrary?.call();

  @override
  Future<void> play() {
    _mute.manualPlaybackRequested();
    return queue.value.isEmpty && _options.value.shuffleWhenEmpty
        ? _playLibrary()
        : _player.play();
  }

  @override
  Future<void> pause() {
    _pauses++;
    _starting = false;
    _headphones.cancel();
    _mute.cancel();
    return _player.pause();
  }

  @override
  Future<void> seek(Duration position) {
    return _player.seek(position);
  }

  @override
  Future<void> skipToNext() async {
    final next =
        _relativeIndex(1) ??
        relativeQueueIndex(
          playOrder: _player.effectiveIndices,
          currentIndex: _player.currentIndex,
          offset: 1,
          wrap: true,
        );
    if (next != null) {
      onListenerMove?.call(ListenerMove.skip);
      final pauses = _pauses;
      await _goTo(next);
      await _playUnless(pauses);
    }
  }

  /// Restarts the current track if it is more than a few seconds in,
  /// otherwise goes to the previous one.
  @override
  Future<void> skipToPrevious() async {
    final pauses = _pauses;
    final previous = _relativeIndex(-1);
    if (_player.position > const Duration(seconds: 3) || previous == null) {
      onListenerMove?.call(ListenerMove.replay);
      await _player.seek(Duration.zero);
    } else {
      onListenerMove?.call(ListenerMove.previous);
      await _goTo(previous);
    }
    await _playUnless(pauses);
  }

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    // A queue that repeats is only what was chosen.
    if (repeatMode != AudioServiceRepeatMode.none) await _dropAutoplay();
    await _player.setLoopMode(switch (repeatMode) {
      AudioServiceRepeatMode.none => LoopMode.off,
      AudioServiceRepeatMode.one => LoopMode.one,
      AudioServiceRepeatMode.all ||
      AudioServiceRepeatMode.group => LoopMode.all,
    });
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    final enabled = shuffleMode != AudioServiceShuffleMode.none;
    // Autoplay's songs stay behind the chosen ones: it adds them again.
    await _dropAutoplay();
    if (enabled) await _player.shuffle();
    await _player.setShuffleModeEnabled(enabled);
  }

  @override
  Future<void> stop() async {
    _headphones.cancel();
    sleepTimer.cancel();
    await _player.stop();
    await super.stop();
  }

  /// Whether swiping the app away ends the music even while it plays.
  bool Function() stopWhenCleared = () => false;

  /// Whether the app's task goes for another reason than being swiped away.
  bool Function() taskRemovalIgnored = () => false;

  /// Swiping the app away while paused ends the session; while playing, the
  /// music carries on in the background unless the user chose otherwise.
  @override
  Future<void> onTaskRemoved() async {
    if (taskRemovalIgnored()) return;
    if (!_player.playing || stopWhenCleared()) await stop();
  }
}
