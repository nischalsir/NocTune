import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../../data/models/track.dart';
import '../../third_party/mornye/automix_analyzer.dart';
import '../../third_party/mornye/automix_options.dart';
import '../../third_party/mornye/headphone_resume.dart';
import '../audio_output/audio_output_channel.dart';
import '../audio_output/audio_output_settings.dart';
import '../equalizer/equalizer_settings.dart';
import 'auto_mixer.dart';
import 'playback_mapping.dart';
import 'playback_options.dart';
import 'playing_format.dart';
import 'queue_shuffle_order.dart';
import 'sleep_timer.dart';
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

  /// What to do with every song, as [applyOptions] was last told.
  ValueListenable<PlaybackOptions> get options => _options;
  final _options = ValueNotifier(const PlaybackOptions());

  /// Goes on when headphones connect, as the options say.
  late final _headphones = HeadphoneResumer(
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
  double _boostDb = 0;

  /// Blends songs into each other once it can read them.
  AutoMixer? _mixer;
  late final _mixing = _Mixing(this);
  set mixWindows(MixWindowReader read) {
    if (!Platform.isAndroid) return;
    _mixer = AutoMixer(_mixing, AutoMixAnalyzer(read));
    _watchForMix();
  }

  /// Whether two songs are being blended now.
  bool get isMixing => _mixer?.isMixing ?? false;

  void _watchForMix() =>
      _mixer?.watch(_options.value.autoMix && _player.playing);

  late final sleepTimer = SleepTimer(
    pause: pause,
    setGain: (gain) {
      _sleepGain = gain;
      unawaited(_applyVolume());
    },
    setPauseAtEnd: (enabled) {
      if (enabled) _mixer?.interrupt();
      unawaited(_player.setPauseAtEndOfMediaItems(enabled));
    },
  );

  QueueShuffleOrder _shuffleOrder = QueueShuffleOrder();

  /// The songs autoplay offered for this queue that the listener took out.
  final dismissedAutoplay = <String>{};

  /// Told of what the listener does with the playing song, just before it
  /// happens.
  void Function(ListenerMove move)? onListenerMove;

  final _errors = StreamController<String>.broadcast();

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

  /// The preamp, the levelling and gain of the song and the sleep timer
  /// together.
  ///
  /// Below the file's own level the player turns itself down, which is
  /// always clean. Above it there is nothing to turn up, so Android's
  /// loudness enhancer makes up the difference.
  Future<void> _applyVolume() async {
    final db = _songDb;
    final tail = _mixing.tail;
    // The enhancer works on both players of a mix.
    final boost = math.max(
      math.max(db, 0.0),
      tail == null ? 0.0 : _mixing.tailDb,
    );
    double volume(double db, double part) =>
        math.pow(10, (db - boost) / 20).toDouble() * _sleepGain * part;
    unawaited(tail?.setVolume(volume(_mixing.tailDb, _mixing.tailGain)));
    await _player.setVolume(volume(db, _mixing.gain));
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
    final speed = tempo.speed * _mixing.rate;
    if (_player.speed != speed) await _player.setSpeed(speed);
    if (Platform.isAndroid && _player.pitch != tempo.pitchFactor) {
      await _player.setPitch(tempo.pitchFactor);
    }
  }

  /// Plays as [options] say from now on.
  Future<void> applyOptions(PlaybackOptions options) async {
    final before = _options.value;
    _options.value = options;
    if (before.tempo != options.tempo) _mixer?.interrupt();
    if (before.autoMix != options.autoMix) _watchForMix();
    if (before.headphoneResume != options.headphoneResume) {
      unawaited(
        _headphones.configure(
          options.headphoneResume,
          session: await AudioSession.instance,
        ),
      );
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
    _mixer?.interrupt();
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
    _mixer?.interrupt();
    await _audioOutput.configure(settings);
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
          _mixer?.interrupt();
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
      mediaItem.add(renewed(item));
    }
  }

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
    await _player.setAudioSources(
      items.map(_sourceFor).toList(),
      initialIndex: index,
      initialPosition: position,
      shuffleOrder: _shuffleOrder = QueueShuffleOrder(),
    );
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
      _watchForMix();
      _stoppedAt = playing ? null : DateTime.now();
      if (playing) _headphones.cancel();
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
    mediaItem.add(item);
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
    mediaItem.add(updatedItem);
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

  void _onError(PlayerException error) {
    final index = error.index;
    final items = queue.value;
    final item = index != null && index < items.length ? items[index] : null;
    final title = item?.title ?? 'This track';
    _errors.add(
      "$title can't be played. The file may be corrupt or use a format "
      "this device doesn't support.",
    );
    // Move past the bad file rather than stalling the queue.
    final next = _relativeIndex(1);
    if (next != null && next != index) {
      _player.seek(Duration.zero, index: next);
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

  /// Replaces the queue with [tracks] and starts playing at [initialIndex].
  Future<void> playTracks(List<Track> tracks, {int initialIndex = 0}) async {
    if (tracks.isEmpty) return;
    await loadTracks(tracks, index: initialIndex);
    await _player.play();
  }

  /// Replaces the queue with [tracks], cued at [index] and [position] but
  /// not playing. Used to bring back the previous session at launch.
  Future<void> loadTracks(
    List<Track> tracks, {
    int index = 0,
    Duration position = Duration.zero,
  }) async {
    if (tracks.isEmpty) return;
    final items = tracks.map(mediaItemFromTrack).toList();
    _mixer?.interrupt();
    dismissedAutoplay.clear();
    queue.add(items);
    mediaItem.add(items[index]);
    await _player.setAudioSources(
      items.map(_sourceFor).toList(),
      initialIndex: index,
      initialPosition: position,
      shuffleOrder: _shuffleOrder = QueueShuffleOrder(),
    );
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
    _mixer?.interrupt();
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

  @override
  Future<void> skipToQueueItem(int index) async {
    _mixer?.interrupt();
    onListenerMove?.call(ListenerMove.skip);
    await _player.seek(Duration.zero, index: index);
    await _player.play();
  }

  // ---- Transport ----

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() {
    _headphones.cancel();
    return _player.pause();
  }

  @override
  Future<void> seek(Duration position) {
    _mixer?.interrupt();
    return _player.seek(position);
  }

  @override
  Future<void> skipToNext() async {
    _mixer?.interrupt();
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
      await _player.seek(Duration.zero, index: next);
      if (!_player.playing) await _player.play();
    }
  }

  /// Restarts the current track if it is more than a few seconds in,
  /// otherwise goes to the previous one.
  @override
  Future<void> skipToPrevious() async {
    _mixer?.interrupt();
    final previous = _relativeIndex(-1);
    if (_player.position > const Duration(seconds: 3) || previous == null) {
      onListenerMove?.call(ListenerMove.replay);
      await _player.seek(Duration.zero);
    } else {
      onListenerMove?.call(ListenerMove.previous);
      await _player.seek(Duration.zero, index: previous);
    }
    if (!_player.playing) await _player.play();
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

  /// Swiping the app away while paused ends the session; while playing, the
  /// music carries on in the background unless the user chose otherwise.
  @override
  Future<void> onTaskRemoved() async {
    if (!_player.playing || stopWhenCleared()) await stop();
  }
}

/// Lets [AutoMixer] have the players of a [NocAudioHandler].
class _Mixing implements MixHost {
  _Mixing(this._handler);

  final NocAudioHandler _handler;
  AudioPlayer get _player => _handler._player;

  /// Plays the end of a song while the next one is already on.
  AudioPlayer? tail;

  /// How loud the song it plays is to be.
  double tailDb = 0;
  double gain = 1;
  double tailGain = 0;
  double rate = 1;

  @override
  MixPair? get pair {
    final options = _handler._options.value;
    final items = _handler.queue.value;
    final index = _player.currentIndex;
    final nextIndex = _handler._relativeIndex(1);
    final duration = _player.duration;
    if (!options.autoMix ||
        !_player.playing ||
        _player.loopMode == LoopMode.one ||
        _handler.sleepTimer.state.value.endOfSong ||
        duration == null ||
        index == null ||
        nextIndex == null ||
        index >= items.length ||
        nextIndex >= items.length) {
      return null;
    }
    final current = items[index];
    final next = items[nextIndex];
    final nextDuration = next.duration;
    // Only songs on the phone: one from the internet would be fetched again.
    if (current.id == next.id ||
        !_isHere(current) ||
        !_isHere(next) ||
        nextDuration == null ||
        _handler._tempoOf(current.id) != _handler._tempoOf(next.id) ||
        options.albumsStraight && continuesAlbum(current, next)) {
      return null;
    }
    return (
      outgoing: (uri: current.id, duration: duration),
      incoming: (uri: next.id, duration: nextDuration),
    );
  }

  static bool _isHere(MediaItem item) {
    final uri = Uri.tryParse(item.id);
    return uri != null && (uri.isScheme('file') || uri.isScheme('content'));
  }

  @override
  AutoMixOptions get mixOptions => _handler._options.value.mix;

  @override
  bool get limitGain =>
      _handler._boostDb > 0 || (_handler._equalizerSettings?.enabled ?? false);

  @override
  double get speed => _handler._tempoOf(_handler.mediaItem.value?.id).speed;

  @override
  Duration get position => _player.position;

  @override
  Future<MixClock?> get clock => _player.clock;

  @override
  Future<MixClock?> get tailClock async => tail?.clock;

  @override
  Future<void> openTail(String uri, Duration position) async {
    final player = tail = AudioPlayer(
      handleInterruptions: false,
      handleAudioSessionActivation: false,
      forMixing: true,
    );
    tailDb = _handler._songDb;
    tailGain = 0;
    final tempo = _handler._tempoOf(uri);
    await player.setVolume(0);
    await player.setSpeed(tempo.speed);
    await player.setPitch(tempo.pitchFactor);
    await player.setAudioSource(
      AudioSource.uri(Uri.parse(uri)),
      initialPosition: position,
    );
    final session = _player.androidAudioSessionId;
    if (session != null) await player.joinAudioSession(session);
  }

  @override
  void playTail() => unawaited(tail?.play());

  @override
  Future<void> setTailSpeed(double factor) async =>
      tail?.setSpeed(speed * factor);

  @override
  Future<void> setTailPitch(double factor) async => tail?.setPitch(
    _handler._tempoOf(_handler.mediaItem.value?.id).pitchFactor * factor,
  );

  @override
  Future<void> setTailEffect({
    required bool lowPass,
    required bool highPass,
    required bool echo,
    required double wet,
  }) async => tail?.setMixEffect(
    lowPass: lowPass,
    highPass: highPass,
    echo: echo,
    wet: wet,
  );

  @override
  Future<void> closeTail() async {
    final player = tail;
    tail = null;
    await player?.dispose();
  }

  @override
  Future<void> setGains({required double main, required double tail}) {
    gain = main;
    tailGain = tail;
    return _handler._applyVolume();
  }

  @override
  Future<void> setRate(double rate) {
    this.rate = rate;
    return _handler._applyTempo();
  }

  @override
  Future<void> advance(Duration position) async {
    final next = _handler._relativeIndex(1);
    if (next != null) await _player.seek(position, index: next);
  }
}
