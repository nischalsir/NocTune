import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/audio_format.dart';
import '../../core/loudness_tags.dart';
import '../../core/tags/tag_editor.dart';
import '../../core/tr.dart';
import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../playback/analysis/audio_analysis.dart';
import '../settings/settings_actions.dart';
import 'collection_actions.dart';
import 'song_files.dart';

enum _Tool { loudness, plain, convert }

/// What can be done to the files of [tracks]: loudness tags and copies in
/// another format.
Future<void> showSongTools(
  BuildContext context,
  WidgetRef ref,
  List<Track> tracks,
) async {
  final songs = [
    for (final track in tracks)
      if (AudioAnalysisService.supports(track)) track,
  ];
  if (songs.isEmpty) return;
  final changeable = songs.where(SongFiles.canChange).toList();
  final chosen = await showSettingsChoices<_Tool>(
    context,
    title: tr('File tools'),
    choices: [
      if (changeable.isNotEmpty) ...[
        (
          value: _Tool.loudness,
          icon: CupertinoIcons.waveform,
          title: tr('Add loudness tags'),
          subtitle: tr('Measures the sound and writes ReplayGain tags'),
        ),
        (
          value: _Tool.plain,
          icon: CupertinoIcons.minus_circle,
          title: tr('Remove loudness tags'),
          subtitle: tr('Takes ReplayGain tags out again'),
        ),
      ],
      (
        value: _Tool.convert,
        icon: CupertinoIcons.arrow_2_squarepath,
        title: tr('Convert'),
        subtitle: tr('Saves a copy in another format'),
      ),
    ],
  );
  if (chosen == null || !context.mounted) return;
  await switch (chosen) {
    _Tool.loudness => _addLoudness(context, ref, changeable),
    _Tool.plain => _removeLoudness(context, ref, changeable),
    _Tool.convert => _convert(context, ref, songs),
  };
}

/// Works through [songs] one at a time under a dialog that says how far it
/// is. [work] gets a way to be given up. Returns how many were done and why
/// the first that failed did.
Future<({int done, bool stopped, String? failure})> runThroughSongs(
  BuildContext context, {
  required String title,
  required List<Track> songs,
  required AnalysisRequest<void> Function(Track song) work,
}) async {
  final at = ValueNotifier(0);
  var stopped = false;
  void Function()? giveUp;
  final navigator = Navigator.of(context, rootNavigator: true);
  Route<void>? route;
  final shown = showNocDialog<void>(
    context,
    dismissible: false,
    builder: (context) {
      route ??= ModalRoute.of(context);
      return PopScope(
        canPop: false,
        child: NocDialogCard(
          title: title,
          actions: [
            PillButton(
              label: tr('Stop'),
              onTap: () {
                stopped = true;
                giveUp?.call();
                navigator.pop();
              },
            ),
          ],
          children: [
            ValueListenableBuilder(
              valueListenable: at,
              builder: (context, index, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    songs[index].title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (songs.length > 1)
                    Text(
                      tr('{number} of {total}', {
                        'number': index + 1,
                        'total': songs.length,
                      }),
                    ),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: songs.length > 1 ? index / songs.length : null,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
  var done = 0;
  String? failure;
  for (final (index, song) in songs.indexed) {
    if (stopped) break;
    at.value = index;
    final request = work(song);
    giveUp = request.cancel;
    try {
      // A request that is given up never answers.
      await Future.any([request.result, shown]);
      if (!stopped) done++;
    } on SongFileException catch (error) {
      failure ??= '${song.title}: ${error.message}';
    } on AudioAnalysisException catch (error) {
      failure ??= '${song.title}: ${error.message}';
    } on UnsupportedAudioException {
      failure ??= tr("{song}: NocTune can't decode this song.", {
        'song': song.title,
      });
    }
  }
  if (!stopped && navigator.mounted) {
    if (route case final route? when route.isActive) {
      navigator.removeRoute(route);
    }
  }
  return (done: done, stopped: stopped, failure: failure);
}

void tellAbout(ScaffoldMessengerState messenger, String text) {
  if (!messenger.mounted) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// Has the phone ask about [songs]. False, once said why, when they can't
/// be changed.
Future<bool> mayChangeSongs(
  ScaffoldMessengerState messenger,
  SongFiles files,
  List<Track> songs,
) async {
  try {
    return await files.mayChange(songs);
  } on SongFileException catch (error) {
    tellAbout(messenger, error.message);
    return false;
  }
}

Future<void> _addLoudness(
  BuildContext context,
  WidgetRef ref,
  List<Track> songs,
) async {
  // Read now: the row that opened this may be gone by the time it ends.
  final files = ref.read(songFilesProvider);
  final analysis = ref.read(audioAnalysisServiceProvider);
  final repository = ref.read(libraryRepositoryProvider);
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final sure = await confirmSetting(
    context,
    title: tr('Add loudness tags'),
    message: [
      tr(
        '{count, plural, =1{NocTune measures 1 song and writes ReplayGain tags into its file. The sound itself stays as it is.} other{NocTune measures {count} songs and writes ReplayGain tags into their files. The sound itself stays as it is.}}',
        {'count': songs.length},
      ),
    ],
    confirm: tr('Add tags'),
    destructive: false,
  );
  if (!sure || !await mayChangeSongs(messenger, files, songs)) return;
  if (!navigator.mounted) return;

  // Every song that was measured, by its place on the phone.
  final measured = <String, SongLoudness>{};
  final result = await runThroughSongs(
    navigator.context,
    title: tr('Measuring loudness'),
    songs: songs,
    work: (song) => AnalysisRequest(() async {
      final loudness = await analysis.measureLoudness(song);
      if (loudness == null) {
        throw SongFileException(tr('There is only silence in it.'));
      }
      await files.change(
        song,
        TagEdit(fields: trackGainTags(loudness.lufs, loudness.peak)),
      );
      measured[song.uri] = loudness;
    }(), () {}),
  );

  // An album that was measured whole is also given the loudness it has
  // together.
  final albums = <String, List<Track>>{};
  for (final song in songs) {
    final album = song.album?.trim() ?? '';
    if (album.isNotEmpty && measured.containsKey(song.uri)) {
      (albums[_albumKey(song)] ??= []).add(song);
    }
  }
  final whole = <String, int>{};
  for (final track in await repository.tracks()) {
    final key = _albumKey(track);
    if (albums.containsKey(key)) whole[key] = (whole[key] ?? 0) + 1;
  }
  final complete = [
    for (final MapEntry(:key, value: tracks) in albums.entries)
      if (tracks.length > 1 && whole[key] == tracks.length) tracks,
  ];
  if (complete.isNotEmpty && !result.stopped && navigator.mounted) {
    final edits = <String, TagEdit>{};
    for (final tracks in complete) {
      final all = [for (final track in tracks) measured[track.uri]!];
      final lufs = togetherLufs([for (final one in all) one.blocks]);
      if (lufs == null) continue;
      final peak = all.map((one) => one.peak).reduce((a, b) => a > b ? a : b);
      for (final track in tracks) {
        edits[track.uri] = TagEdit(fields: albumGainTags(lufs, peak));
      }
    }
    await runThroughSongs(
      navigator.context,
      title: tr('Writing album loudness'),
      songs: [
        for (final tracks in complete)
          for (final track in tracks)
            if (edits.containsKey(track.uri)) track,
      ],
      work: (song) =>
          AnalysisRequest(files.change(song, edits[song.uri]!), () {}),
    );
  }
  tellAbout(
    messenger,
    result.failure ??
        tr('Loudness tags added to {share}', {
          'share': _share(result.done, songs.length),
        }),
  );
}

String _share(int done, int all) => done == all
    ? songCount(all)
    : tr('{done} of {songs}', {'done': done, 'songs': songCount(all)});

String _albumKey(Track track) =>
    '${track.album?.trim()}|${track.albumArtist?.trim() ?? track.folder}'
        .toLowerCase();

Future<void> _removeLoudness(
  BuildContext context,
  WidgetRef ref,
  List<Track> songs,
) async {
  final files = ref.read(songFilesProvider);
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final sure = await confirmSetting(
    context,
    title: tr('Remove loudness tags?'),
    message: [
      tr(
        'ReplayGain tags are taken out of {songCount}. The sound '
        'itself stays as it is.',
        {'songCount': songCount(songs.length)},
      ),
    ],
    confirm: tr('Remove tags'),
  );
  if (!sure || !await mayChangeSongs(messenger, files, songs)) return;
  if (!navigator.mounted) return;
  final result = await runThroughSongs(
    navigator.context,
    title: tr('Removing loudness tags'),
    songs: songs,
    work: (song) => AnalysisRequest(
      files.change(song, const TagEdit(fields: noGainTags)),
      () {},
    ),
  );
  tellAbout(
    messenger,
    result.failure ??
        tr('Loudness tags removed from {share}', {
          'share': _share(result.done, songs.length),
        }),
  );
}

Future<void> _convert(
  BuildContext context,
  WidgetRef ref,
  List<Track> songs,
) async {
  final files = ref.read(songFilesProvider);
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  // Making a lossless file of a lossy song only makes it larger.
  final lossless = songs.every((song) => isLossless(song.codec));
  final chosen = await showSettingsChoices<({SongFormat format, int bitrate})>(
    context,
    title: tr('Convert to'),
    choices: [
      if (lossless)
        (
          value: (format: SongFormat.flac, bitrate: 0),
          icon: CupertinoIcons.waveform,
          title: tr('FLAC'),
          subtitle: tr('Lossless, up to 24-bit'),
        ),
      for (final (kbps, note) in [
        (320, tr('Highest quality')),
        (256, tr('High quality')),
        (192, tr('Good quality, smaller')),
        (128, tr('Smallest')),
      ])
        (
          value: (format: SongFormat.aac, bitrate: kbps * 1000),
          icon: CupertinoIcons.music_note,
          title: tr('AAC {kbps} kbps', {'kbps': kbps}),
          subtitle: note,
        ),
    ],
  );
  if (chosen == null || !navigator.mounted) return;
  final sure = await confirmSetting(
    navigator.context,
    title: tr('Convert to {chosen}?', {'chosen': chosen.format.label}),
    message: [
      tr(
        '{count, plural, =1{A copy of 1 song is saved in Music/NocTune and added to your library. The original stays as it is.} other{A copy of {count} songs is saved in Music/NocTune and added to your library. The original files stay as they are.}}',
        {'count': songs.length},
      ),
      if (!lossless)
        tr(
          'These songs are already compressed, so a copy sounds a little worse '
          'and is not always smaller.',
        ),
    ],
    confirm: tr('Convert'),
    destructive: false,
  );
  if (!sure || !navigator.mounted) return;
  final result = await runThroughSongs(
    navigator.context,
    title: tr('Converting to {chosen}', {'chosen': chosen.format.label}),
    songs: songs,
    work: (song) =>
        files.convert(song, format: chosen.format, bitrate: chosen.bitrate),
  );
  if (result.done == 0 && result.failure == null) return;
  tellAbout(
    messenger,
    result.failure ??
        tr(
          'Converted {share} to '
          '{chosen}',
          {
            'share': _share(result.done, songs.length),
            'chosen': chosen.format.label,
          },
        ),
  );
}
