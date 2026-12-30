// From Mornye (lib/widgets/song_share_sheet.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: a song goes out
// as its name or as its file, and there are no links to online services.

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/tr.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/settings_rows.dart';

/// The text a song is shared as: its title, then its artist when it has one.
String songShareText(String title, String? artist) {
  final by = artist?.trim() ?? '';
  return by.isEmpty ? title.trim() : '${title.trim()} - $by';
}

/// The most songs a shared playlist lists, so the message stays sendable.
const playlistShareLimit = 200;

/// The text a playlist is shared as: its name, then its songs in order.
String playlistShareText(String name, List<Track> tracks) => [
  name.trim(),
  '',
  for (final (index, track) in tracks.take(playlistShareLimit).indexed)
    '${index + 1}. ${songShareText(track.title, track.artist)}',
  if (tracks.length > playlistShareLimit)
    tr('and {tracks} more', {'tracks': tracks.length - playlistShareLimit}),
].join('\n');

/// Where a tablet's share panel points: at [context]'s widget.
Rect? _originOf(BuildContext context) {
  final box = context.findRenderObject();
  return box is RenderBox && box.hasSize
      ? box.localToGlobal(Offset.zero) & box.size
      : null;
}

/// Shares a playlist as text: it has no link of its own, and its songs are
/// what the other person can look up.
Future<void> sharePlaylist(
  BuildContext context, {
  required String name,
  required List<Track> tracks,
}) => SharePlus.instance.share(
  ShareParams(
    text: playlistShareText(name, tracks),
    subject: name.trim(),
    sharePositionOrigin: _originOf(context),
  ),
);

/// Shares [track] as its name or, for a song in the library, as its file.
Future<void> shareTrack(BuildContext context, Track track) async {
  final text = songShareText(track.title, track.artist);
  final origin = _originOf(context);
  var asFile = false;
  if (track.id != 0) {
    final chosen = await showSettingsChoices<bool>(
      context,
      title: tr('Share song'),
      choices: [
        (
          value: false,
          icon: CupertinoIcons.textformat,
          title: tr('Song name'),
          subtitle: tr('The title and artist as text'),
        ),
        (
          value: true,
          icon: CupertinoIcons.music_note,
          title: tr('Audio file'),
          subtitle: track.fileName,
        ),
      ],
    );
    if (chosen == null) return;
    asFile = chosen;
  }
  unawaited(
    SharePlus.instance.share(
      asFile
          ? ShareParams(files: [XFile(track.uri)], sharePositionOrigin: origin)
          : ShareParams(text: text, sharePositionOrigin: origin),
    ),
  );
}
