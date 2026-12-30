import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/providers.dart';
import '../../core/kept_options.dart';
import '../../core/tr.dart';
import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import '../../data/models/track.dart';
import '../extensions/download_finisher.dart';
import '../extensions/download_options.dart';
import '../extensions/download_reorganizer.dart';
import '../extensions/extension_controller.dart';
import 'collection_actions.dart' show songCount;

const _channel = MethodChannel('noctune/delete_audio');

/// Why a track's file could not be deleted, in words for the user.
class DeleteFailed implements Exception {
  const DeleteFailed(this.reason);

  final String reason;
}

/// How many songs Android is asked about in one question.
const _perQuestion = 500;

/// Removes tracks' files from the device for good and gives each track whose
/// file is gone. It ends early when the user answers no to the phone's own
/// question, and with [DeleteFailed] when a file cannot be deleted.
final trackFileDeleterProvider =
    Provider<Stream<Track> Function(List<Track> tracks)>((ref) {
      final musicDir = ref.watch(appPathsProvider).musicDir;

      /// Takes along what a download came with, and the folders it leaves empty
      /// where the listener wants that.
      Future<void> tidy(Track track) async {
        // It can be downloaded again now.
        ref
            .read(extensionControllerProvider.notifier)
            .forgetDownload(track.uri);
        final options = ref.read(keptOptionsProvider);
        final root = downloadFolder(options, musicDir);
        if (!p.isWithin(root, track.uri)) return;
        for (final ending in kSongSidecars) {
          try {
            await File('${p.withoutExtension(track.uri)}$ending').delete();
          } on FileSystemException {
            // It had none.
          }
        }
        if (!options.of(DownloadOptions.removeEmpty)) return;
        final folder = Directory(p.dirname(track.uri));
        final cover = File(p.join(folder.path, 'folder.jpg'));
        try {
          final left = await folder.list().toList();
          if (left.length == 1 && p.equals(left.single.path, cover.path)) {
            await cover.delete();
          }
        } on FileSystemException {
          return;
        }
        await removeEmptyFolders(folder.path, root: root);
      }

      /// A download in a shared folder is NocTune's own file, unless the app was
      /// installed anew since.
      Future<bool> deletedDownload(Track track) async {
        final root = downloadFolder(ref.read(keptOptionsProvider), musicDir);
        if (!p.isWithin(root, track.uri)) return false;
        try {
          await File(track.uri).delete();
          return true;
        } on FileSystemException {
          return false;
        }
      }

      return (tracks) async* {
        try {
          final shared = <Track>[];
          for (final track in tracks) {
            // What NocTune imported lives in its own folder and is its to delete.
            if (p.isWithin(musicDir, track.uri)) {
              await File(track.uri).delete();
            } else if (!await deletedDownload(track)) {
              shared.add(track);
              continue;
            }
            await tidy(track);
            yield track;
          }
          if (shared.isEmpty) return;
          if (!Platform.isAndroid) {
            throw DeleteFailed(
              tr('On this device NocTune can only delete files it imported.'),
            );
          }
          // Anything else is shared storage, where Android asks the user itself.
          for (var at = 0; at < shared.length; at += _perQuestion) {
            final part = shared.skip(at).take(_perQuestion).toList();
            final gone = await _channel.invokeListMethod<String>('delete', {
              'paths': [for (final track in part) track.uri],
            });
            if (gone == null || gone.isEmpty) return;
            for (final track in part) {
              if (!gone.contains(track.uri)) continue;
              await tidy(track);
              yield track;
            }
            if (gone.length < part.length) {
              throw DeleteFailed(tr('The phone no longer lists every file.'));
            }
          }
        } on FileSystemException catch (error) {
          throw DeleteFailed(error.osError?.message ?? error.message);
        } on PlatformException catch (error) {
          throw DeleteFailed(error.message ?? tr('The phone refused.'));
        }
      };
    });

/// Asks first, then removes [track]'s file from the device and the track
/// from the library and the queue.
Future<void> deleteTrack(BuildContext context, WidgetRef ref, Track track) =>
    deleteTracks(context, ref, [track]);

/// [deleteTrack] for several at once. The first that cannot be deleted, or
/// that the phone's own question is answered no for, ends it.
Future<void> deleteTracks(
  BuildContext context,
  WidgetRef ref,
  List<Track> tracks,
) async {
  if (tracks.isEmpty) return;
  // Read now: the widget that opened this may be gone by the time it ends.
  final handler = ref.read(audioHandlerProvider);
  final repository = ref.read(libraryRepositoryProvider);
  final deleteFiles = ref.read(trackFileDeleterProvider);
  final messenger = ScaffoldMessenger.of(context);
  final one = tracks.length == 1;

  final confirmed = await showNocDialog<bool>(
    context,
    builder: (context) => NocDialogCard(
      title: one
          ? tr('Delete this song?')
          : tr('Delete {tracks} songs?', {'tracks': tracks.length}),
      actions: [
        PillButton(
          label: tr('Delete'),
          destructive: true,
          onTap: () => Navigator.of(context).pop(true),
        ),
        PillButton(
          label: tr('Cancel'),
          onTap: () => Navigator.of(context).pop(false),
        ),
      ],
      children: [
        Text(
          one
              ? tr(
                  '"{tracks}" is removed from this device for '
                  'good. This cannot be undone.',
                  {'tracks': tracks.single.title},
                )
              : tr(
                  'They are removed from this device for good. This cannot be '
                  'undone.',
                ),
        ),
      ],
    ),
  );
  if (confirmed != true) return;

  var deleted = 0;
  String? failure;
  try {
    await for (final track in deleteFiles(tracks)) {
      await handler.removeTrack(track);
      await repository.removeTracks([track.uri]);
      deleted++;
    }
  } on DeleteFailed catch (failed) {
    final left = tracks.length - deleted;
    failure = tr(
      "Couldn't delete {value}. "
      '{reason}',
      {
        'value': one ? tracks.single.title : songCount(left),
        'reason': failed.reason,
      },
    );
  }
  final message =
      failure ??
      switch (deleted) {
        0 => null,
        1 => tr('Deleted {tracks}', {'tracks': tracks.first.title}),
        _ => tr('Deleted {deleted} songs', {'deleted': deleted}),
      };
  if (message == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
