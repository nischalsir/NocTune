// From Mornye (lib/screens/repo/shelf/shelf_ability.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's own extensions.

import 'package:flutter/material.dart';

import '../../../core/tr.dart';
import '../extension_models.dart';

/// What an extension can bring to the app, in the order of the tabs.
enum ExtensionAbility {
  songs(Icons.download, 0, {
    'download',
    'downloads',
    'downloader',
    'lossless',
    'search',
    'streaming',
    'flac',
    'aac',
  }),
  lyrics(Icons.lyrics, 62, {'lyrics', 'karaoke'}),
  fresh(Icons.trending_up, -78, {
    'homefeed',
    'home-feed',
    'charts',
    'discover',
    'new-releases',
  }),
  names(Icons.sell_outlined, 118, {'metadata', 'covers', 'artwork', 'tagging'}),
  lists(Icons.queue_music, -128, {'playlist', 'playlists'});

  const ExtensionAbility(this.icon, this.hueTurn, this._tags);

  final IconData icon;

  /// How far its picture turns the hue of the theme, in degrees.
  final double hueTurn;

  final Set<String> _tags;

  /// What [extension] does. Playlists have no capability of their own, so
  /// the [tags] of its repository tell about them.
  static List<ExtensionAbility> of(
    InstalledExtension extension, {
    List<String> tags = const [],
  }) {
    final offered = [
      for (final ability in values)
        if (ability._tags.any(tags.contains)) ability,
    ];
    final found = [
      if (extension.hasDownloadProvider || extension.hasCustomSearch) songs,
      if (extension.hasLyricsProvider) lyrics,
      if (extension.hasHomeFeed) fresh,
      if (extension.hasMetadataProvider) names,
      if (offered.contains(lists)) lists,
    ];
    return found.isEmpty ? offered : found;
  }

  String get title => switch (this) {
    songs => tr('Songs'),
    lyrics => tr('Lyrics'),
    fresh => tr('New music'),
    names => tr('Covers'),
    lists => tr('Playlists'),
  };

  /// The line under its picture.
  String get caption => switch (this) {
    songs => tr('Find songs and download them'),
    lyrics => tr('Word by word, while a song plays'),
    fresh => tr('What is new and what everybody plays'),
    names => tr('The right name and cover on every file'),
    lists => tr('Your playlists, brought over'),
  };

  /// The same line while nothing installed brings it.
  String get missing => switch (this) {
    songs => tr('Nothing finds songs yet'),
    lyrics => tr('Nothing brings lyrics yet'),
    fresh => tr('Nothing brings charts yet'),
    names => tr('Nothing fixes names and covers yet'),
    lists => tr('Nothing brings playlists over yet'),
  };

  /// What one extension does with it, on that extension's own page.
  String brought({bool downloads = true}) => switch (this) {
    songs => downloads ? tr('Finds and downloads songs') : tr('Finds songs'),
    lyrics => tr('Brings lyrics for your songs'),
    fresh => tr('Shows new music and charts'),
    names => tr('Fills in titles and covers'),
    lists => tr('Brings your playlists over'),
  };
}
