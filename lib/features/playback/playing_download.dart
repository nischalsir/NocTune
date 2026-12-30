import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tr.dart';
import '../../data/models/track.dart';
import '../extensions/download_format_picker.dart';
import '../extensions/extension_actions.dart';
import '../extensions/extension_controller.dart';
import '../extensions/extension_models.dart';
import 'playback_mapping.dart';

/// Whether [item] plays from the internet rather than from the library.
bool playsOnline(MediaItem item, Track? track) =>
    track?.id == 0 ||
    item.id.startsWith('http://') ||
    item.id.startsWith('https://');

/// The song playing from the internet, as the services know it.
ExtensionTrackResult playingOnlineSong(MediaItem item, Track? track) {
  final folder = track?.folder ?? '';
  final sep = folder.indexOf('|');
  final providerId = sep > 0 ? folder.substring(0, sep) : '';
  final extId = sep > 0 && sep + 1 < folder.length
      ? folder.substring(sep + 1)
      : item.title;
  final coverUrl = artUriToPathOrUrl(item.artUri) ?? '';
  return ExtensionTrackResult(
    id: extId,
    title: item.title,
    artist: item.artist ?? '',
    album: item.album ?? '',
    duration: item.duration ?? track?.duration ?? Duration.zero,
    coverUrl: coverUrl.startsWith('http') ? coverUrl : '',
    providerId: providerId,
    providerName: providerId,
    raw: {
      'id': extId,
      'title': item.title,
      'name': item.title,
      'artist': item.artist ?? '',
      'artists': item.artist ?? '',
      'album': item.album ?? '',
      'album_name': item.album ?? '',
      'duration_ms':
          (item.duration ?? track?.duration ?? Duration.zero).inMilliseconds,
      'cover_url': coverUrl.startsWith('http') ? coverUrl : '',
      'provider_id': providerId,
    },
  );
}

/// Asks how to save [extTrack], and saves it to the library.
Future<void> downloadPlayingSong(
  BuildContext context,
  WidgetRef ref,
  ExtensionTrackResult extTrack,
) async {
  final selection = await showExtensionDownloadPicker(
    context,
    ref,
    title: extTrack.title,
    artist: extTrack.artist,
    coverUrl: extTrack.coverUrl,
    recommendedProviderId: extTrack.providerId,
  );
  if (selection == null || !context.mounted) return;
  try {
    final path = await ref
        .read(extensionControllerProvider.notifier)
        .downloadTrack(
          extTrack,
          providerId: selection.providerId,
          quality: selection.qualityId,
        );
    if (!context.mounted) return;
    if (path != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              tr('Downloaded "{extTrack}" to library.', {
                'extTrack': extTrack.title,
              }),
            ),
          ),
        );
    }
  } on Object catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            tr('Download failed: {extensionError}', {
              'extensionError': extensionError(e),
            }),
          ),
        ),
      );
  }
}
