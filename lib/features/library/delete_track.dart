import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/providers.dart';
import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import '../../data/models/track.dart';

const _channel = MethodChannel('noctune/delete_audio');

/// Why a track's file could not be deleted, in words for the user.
class DeleteFailed implements Exception {
  const DeleteFailed(this.reason);

  final String reason;
}

/// Removes a track's file from the device for good. True when it is gone,
/// false when the user answered no to the phone's own question. Throws
/// [DeleteFailed] when it cannot be done.
final trackFileDeleterProvider = Provider<Future<bool> Function(Track track)>((
  ref,
) {
  final musicDir = ref.watch(appPathsProvider).musicDir;
  return (track) async {
    try {
      // What NocTune imported lives in its own folder and is its to delete.
      if (p.isWithin(musicDir, track.uri)) {
        await File(track.uri).delete();
        return true;
      }
      if (!Platform.isAndroid) {
        throw const DeleteFailed(
          'On this device NocTune can only delete files it imported.',
        );
      }
      // Anything else is shared storage, where Android asks the user itself.
      return await _channel.invokeMethod<bool>('delete', {'path': track.uri}) ??
          false;
    } on FileSystemException catch (error) {
      throw DeleteFailed(error.osError?.message ?? error.message);
    } on PlatformException catch (error) {
      throw DeleteFailed(error.message ?? 'The phone refused.');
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
  final deleteFile = ref.read(trackFileDeleterProvider);
  final messenger = ScaffoldMessenger.of(context);
  final one = tracks.length == 1;

  final confirmed = await showNocDialog<bool>(
    context,
    builder: (context) => NocDialogCard(
      title: one ? 'Delete this song?' : 'Delete ${tracks.length} songs?',
      actions: [
        PillButton(
          label: 'Delete',
          destructive: true,
          onTap: () => Navigator.of(context).pop(true),
        ),
        PillButton(
          label: 'Cancel',
          onTap: () => Navigator.of(context).pop(false),
        ),
      ],
      children: [
        Text(
          one
              ? '"${tracks.single.title}" is removed from this device for '
                    'good. This cannot be undone.'
              : 'They are removed from this device for good. This cannot be '
                    'undone.',
        ),
      ],
    ),
  );
  if (confirmed != true) return;

  var deleted = 0;
  String? failure;
  for (final track in tracks) {
    try {
      if (!await deleteFile(track)) break;
    } on DeleteFailed catch (failed) {
      failure = "Couldn't delete ${track.title}. ${failed.reason}";
      break;
    }
    await handler.removeTrack(track);
    await repository.removeTracks([track.uri]);
    deleted++;
  }
  final message =
      failure ??
      switch (deleted) {
        0 => null,
        1 => 'Deleted ${tracks.first.title}',
        _ => 'Deleted $deleted songs',
      };
  if (message == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
