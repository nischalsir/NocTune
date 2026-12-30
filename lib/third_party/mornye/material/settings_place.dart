// From Mornye (lib/screens/settings/places/settings_place.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports.

import 'package:flutter/material.dart';

import '../../../core/tr.dart';

/// The places of Settings, a tile each. Every option lives in one part of one
/// place; only what needs a whole page, such as the equalizer, opens one.
enum SettingsPlace {
  appearance(Icons.palette_outlined, [
    SettingsPart.theme,
    SettingsPart.text,
  ], leads: true),
  layout(Icons.grid_view_outlined, [SettingsPart.layout]),
  player(Icons.smart_display_outlined, [
    SettingsPart.player,
    SettingsPart.lock,
  ]),
  playback(Icons.play_circle_outline, [
    SettingsPart.upNext,
    SettingsPart.controls,
  ], leads: true),
  sound(Icons.graphic_eq, [SettingsPart.sound, SettingsPart.output]),
  lyrics(Icons.lyrics_outlined, [
    SettingsPart.reading,
    SettingsPart.language,
    SettingsPart.sources,
  ]),
  library(Icons.library_music_outlined, [SettingsPart.folders], leads: true),
  downloads(Icons.download_outlined, [SettingsPart.quality], leads: true),
  files(Icons.folder_outlined, [SettingsPart.files, SettingsPart.tags]),
  extensions(Icons.extension_outlined, [SettingsPart.extensions]),
  general(Icons.settings_outlined, [
    SettingsPart.general,
    SettingsPart.outside,
  ], leads: true),
  storage(Icons.storage_outlined, [SettingsPart.storage]),
  backup(Icons.settings_backup_restore, [SettingsPart.backup]),
  accounts(Icons.person_outline, [SettingsPart.accounts]),
  about(Icons.info_outline, [SettingsPart.about]);

  const SettingsPlace(this.icon, this.parts, {this.leads = false});

  final IconData icon;
  final List<SettingsPart> parts;

  /// Whether its tile is a wide one that opens a group of tiles.
  final bool leads;

  String get title => switch (this) {
    appearance => tr('Appearance'),
    playback => tr('Playback'),
    lyrics => tr('Lyrics'),
    library => tr('Library'),
    downloads => tr('Downloads'),
    _ => parts.first.title,
  };
}

/// A part of a [SettingsPlace], with a picture of its own.
enum SettingsPart {
  theme,
  layout,
  text,
  player,
  lock,
  sound,
  upNext,
  controls,
  output,
  reading,
  language,
  sources,
  folders,
  quality,
  extensions,
  files,
  tags,
  storage,
  general,
  outside,
  backup,
  accounts,
  about;

  SettingsPlace get place =>
      SettingsPlace.values.firstWhere((place) => place.parts.contains(this));

  String get title => switch (this) {
    theme => tr('Theme'),
    layout => tr('Layout'),
    text => tr('Text and motion'),
    player => tr('Player'),
    lock => tr('Lock screen'),
    sound => tr('Sound'),
    upNext => tr('Up next'),
    controls => tr('Controls'),
    output => tr('Output'),
    reading => tr('Reading'),
    language => tr('Language'),
    sources => tr('Sources'),
    folders => tr('Folders'),
    quality => tr('Quality'),
    extensions => tr('Extensions'),
    files => tr('Files'),
    tags => tr('Tags'),
    storage => tr('Storage'),
    general => tr('General'),
    outside => tr('Notifications and widgets'),
    backup => tr('Backup'),
    accounts => tr('Accounts'),
    about => tr('About'),
  };
}
