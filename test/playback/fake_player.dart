import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// The platform side of the player is what is stood in for.
// ignore: depend_on_referenced_packages
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';

/// Stands in for Android's side of the player. A song whose address has
/// "bad" in it fails the way Android reports it: an error event that leaves
/// the player idle, and an error for the load it answered.
class FakePlayerPlatform extends JustAudioPlatform {
  FakePlayerPlatform._();

  /// Every address a player was asked to open, in order.
  final opened = <String>[];

  /// The players there are, by their id.
  final players = <String, FakePlayer>{};

  /// Held back until it completes, as over a slow connection.
  Completer<void>? loading;

  /// Holds back the making of a player, as Android's takes a moment to start.
  Completer<void>? starting;

  /// Puts it in place for one test.
  static FakePlayerPlatform install() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const session = MethodChannel('com.ryanheise.audio_session');
    messenger.setMockMethodCallHandler(session, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(session, null));
    final before = JustAudioPlatform.instance;
    final platform = FakePlayerPlatform._();
    JustAudioPlatform.instance = platform;
    addTearDown(() => JustAudioPlatform.instance = before);
    return platform;
  }

  /// The one that plays now, if any does.
  FakePlayer? get active => players.values.lastOrNull;

  @override
  Future<AudioPlayerPlatform> init(InitRequest request) async {
    if (starting case final starting?) await starting.future;
    return players[request.id] = FakePlayer(request.id, this);
  }

  @override
  Future<DisposePlayerResponse> disposePlayer(
    DisposePlayerRequest request,
  ) async {
    players.remove(request.id);
    return DisposePlayerResponse();
  }

  @override
  Future<DisposeAllPlayersResponse> disposeAllPlayers(
    DisposeAllPlayersRequest request,
  ) async {
    players.clear();
    return DisposeAllPlayersResponse();
  }
}

class FakePlayer extends AudioPlayerPlatform {
  FakePlayer(super.id, this._platform);

  final FakePlayerPlatform _platform;
  final _events = StreamController<PlaybackEventMessage>.broadcast();
  final songs = <String>[];
  var index = 0;
  var playing = false;

  /// Android answers a play only once the music pauses or ends.
  Completer<void>? _until;
  var state = ProcessingStateMessage.idle;

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;

  void _tell({int? errorCode, String? error}) => _events.add(
    PlaybackEventMessage(
      processingState: state,
      updateTime: DateTime.now(),
      updatePosition: Duration.zero,
      bufferedPosition: Duration.zero,
      duration: state == ProcessingStateMessage.ready
          ? const Duration(minutes: 3)
          : null,
      icyMetadata: null,
      currentIndex: index,
      androidAudioSessionId: null,
      errorCode: errorCode,
      errorMessage: error,
    ),
  );

  void _open() {
    _platform.opened.add(songs[index]);
    if (songs[index].contains('bad')) {
      state = ProcessingStateMessage.idle;
      _tell(errorCode: 0, error: 'Source error');
      throw PlatformException(
        code: '0',
        message: 'Source error',
        details: {'index': index},
      );
    }
    state = ProcessingStateMessage.ready;
    _tell();
  }

  @override
  Future<LoadResponse> load(LoadRequest request) async {
    songs
      ..clear()
      ..addAll([
        for (final child
            in (request.audioSourceMessage as ConcatenatingAudioSourceMessage)
                .children)
          (child as UriAudioSourceMessage).uri,
      ]);
    index = request.initialIndex ?? 0;
    state = ProcessingStateMessage.loading;
    _tell();
    if (_platform.loading case final loading?) await loading.future;
    _open();
    return LoadResponse(duration: const Duration(minutes: 3));
  }

  @override
  Future<PlayResponse> play(PlayRequest request) async {
    if (playing) return PlayResponse();
    playing = true;
    await (_until = Completer<void>()).future;
    return PlayResponse();
  }

  @override
  Future<PauseResponse> pause(PauseRequest request) async {
    playing = false;
    _until?.complete();
    _until = null;
    return PauseResponse();
  }

  @override
  Future<SeekResponse> seek(SeekRequest request) async {
    if (state != ProcessingStateMessage.idle &&
        state != ProcessingStateMessage.loading) {
      index = request.index ?? index;
      try {
        _open();
      } on PlatformException {
        // Told as an event only.
      }
    }
    return SeekResponse();
  }

  @override
  Future<SetVolumeResponse> setVolume(SetVolumeRequest request) async =>
      SetVolumeResponse();

  @override
  Future<SetSpeedResponse> setSpeed(SetSpeedRequest request) async =>
      SetSpeedResponse();

  @override
  Future<SetPitchResponse> setPitch(SetPitchRequest request) async =>
      SetPitchResponse();

  @override
  Future<SetSkipSilenceResponse> setSkipSilence(
    SetSkipSilenceRequest request,
  ) async => SetSkipSilenceResponse();

  @override
  Future<SetLoopModeResponse> setLoopMode(SetLoopModeRequest request) async =>
      SetLoopModeResponse();

  @override
  Future<SetShuffleModeResponse> setShuffleMode(
    SetShuffleModeRequest request,
  ) async => SetShuffleModeResponse();

  @override
  Future<SetShuffleOrderResponse> setShuffleOrder(
    SetShuffleOrderRequest request,
  ) async => SetShuffleOrderResponse();

  // The queue edited while it plays; the playing song stays the playing one.

  @override
  Future<ConcatenatingInsertAllResponse> concatenatingInsertAll(
    ConcatenatingInsertAllRequest request,
  ) async {
    songs.insertAll(request.index, [
      for (final child in request.children)
        (child as UriAudioSourceMessage).uri,
    ]);
    if (request.index <= index) index += request.children.length;
    _tell();
    return ConcatenatingInsertAllResponse();
  }

  @override
  Future<ConcatenatingRemoveRangeResponse> concatenatingRemoveRange(
    ConcatenatingRemoveRangeRequest request,
  ) async {
    songs.removeRange(request.startIndex, request.endIndex);
    if (request.endIndex <= index) {
      index -= request.endIndex - request.startIndex;
    }
    _tell();
    return ConcatenatingRemoveRangeResponse();
  }

  @override
  Future<ConcatenatingMoveResponse> concatenatingMove(
    ConcatenatingMoveRequest request,
  ) async {
    final playing = songs[index];
    songs.insert(request.newIndex, songs.removeAt(request.currentIndex));
    index = songs.indexOf(playing);
    _tell();
    return ConcatenatingMoveResponse();
  }
}
