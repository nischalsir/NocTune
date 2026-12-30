// From Mornye (lib/screens/settings/profile_share_screen.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only the words and colors of a profile, for NocTune's pages.

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/tr.dart';
import 'profile_overview.dart';

/// The colors that tell songs apart on a shared chart, in a fixed order and
/// checked for color-blind separation on the app's light and dark surfaces.
abstract final class HiResSongColors {
  static const _light = [
    Color(0xFF2A78D6),
    Color(0xFFEB6834),
    Color(0xFF1BAF7A),
    Color(0xFFEDA100),
    Color(0xFFE87BA4),
    Color(0xFF008300),
    Color(0xFF6250D6),
    Color(0xFFE34948),
  ];
  static const _dark = [
    Color(0xFF3987E5),
    Color(0xFFD95926),
    Color(0xFF199E70),
    Color(0xFFC98500),
    Color(0xFFD55181),
    Color(0xFF0CA30C),
    Color(0xFF9085E9),
    Color(0xFFE66767),
  ];

  /// How many songs get a color of their own.
  static const count = 8;

  /// The color of the song in [slot]. Songs past [count] share the theme's
  /// outline color: more hues than that cannot be told apart.
  static Color of(BuildContext context, int slot) {
    final theme = Theme.of(context);
    if (slot >= count) return theme.colorScheme.outline;
    return on(theme.brightness, slot);
  }

  /// The color in [slot] (below [count]) on a [brightness] surface, for
  /// drawings that do not follow the theme.
  static Color on(Brightness brightness, int slot) =>
      (brightness == Brightness.dark ? _dark : _light)[slot % count];
}

/// Minutes under an hour, hours above: one decimal under ten hours, and
/// none for a whole hour.
String profileDuration(int milliseconds) {
  final minutes = (milliseconds / 60000).round();
  if (minutes < 60) return tr('{minutes} min', {'minutes': minutes});
  final hours = milliseconds / 3600000;
  final format = NumberFormat.decimalPattern(appLanguage)
    ..minimumFractionDigits = 0
    ..maximumFractionDigits = hours < 10 ? 1 : 0;
  return tr('{hours} h', {'hours': format.format(hours)});
}

String profilePercent(double share) =>
    NumberFormat.percentPattern(appLanguage).format(share);

IconData profileTraitIcon(ProfileTrait trait) => switch (trait) {
  ProfileTrait.onAStreak => Icons.local_fire_department_outlined,
  ProfileTrait.dailyRitual => Icons.event_repeat_outlined,
  ProfileTrait.marathon => Icons.directions_run,
  ProfileTrait.onTheRise => Icons.trending_up,
  ProfileTrait.audiophile => Icons.graphic_eq,
  ProfileTrait.losslessPurist => Icons.diamond_outlined,
  ProfileTrait.nightOwl => Icons.bedtime_outlined,
  ProfileTrait.earlyBird => Icons.wb_twilight,
  ProfileTrait.daytime => Icons.wb_sunny_outlined,
  ProfileTrait.sunset => Icons.nights_stay_outlined,
  ProfileTrait.weekender => Icons.weekend_outlined,
  ProfileTrait.workday => Icons.work_outline,
  ProfileTrait.loyal => Icons.favorite_outline,
  ProfileTrait.devotee => Icons.album_outlined,
  ProfileTrait.explorer => Icons.explore_outlined,
  ProfileTrait.songHunter => Icons.manage_search,
  ProfileTrait.eclectic => Icons.auto_awesome_outlined,
  ProfileTrait.throwback => Icons.radio_outlined,
  ProfileTrait.freshEars => Icons.new_releases_outlined,
  ProfileTrait.onRepeat => Icons.repeat_one,
  ProfileTrait.patient => Icons.hourglass_bottom,
  ProfileTrait.quickSkipper => Icons.fast_forward_outlined,
};

String profileTraitName(ProfileTraitFact fact) {
  return switch (fact.trait) {
    ProfileTrait.onAStreak => tr('On a streak'),
    ProfileTrait.dailyRitual => tr('Daily ritual'),
    ProfileTrait.marathon => tr('Marathon listener'),
    ProfileTrait.onTheRise => tr('On the rise'),
    ProfileTrait.audiophile => tr('Audiophile'),
    ProfileTrait.losslessPurist => tr('Lossless purist'),
    ProfileTrait.nightOwl => tr('Night owl'),
    ProfileTrait.earlyBird => tr('Early bird'),
    ProfileTrait.daytime => tr('Daytime listener'),
    ProfileTrait.sunset => tr('Sunset listener'),
    ProfileTrait.weekender => tr('Weekend listener'),
    ProfileTrait.workday => tr('Workday soundtrack'),
    ProfileTrait.loyal => tr('Loyal fan'),
    ProfileTrait.devotee => tr('{genre} at heart', {'genre': fact.subject}),
    ProfileTrait.explorer => tr('Explorer'),
    ProfileTrait.songHunter => tr('Song hunter'),
    ProfileTrait.eclectic => tr('Eclectic'),
    ProfileTrait.throwback => tr('Throwback lover'),
    ProfileTrait.freshEars => tr('Fresh ears'),
    ProfileTrait.onRepeat => tr('On repeat'),
    ProfileTrait.patient => tr('Lets it play'),
    ProfileTrait.quickSkipper => tr('Quick skipper'),
  };
}

/// The first [count] trait names in one short line, for under the name.
String? profileTraitLine(List<ProfileTraitFact> traits, {int count = 2}) =>
    traits.isEmpty
    ? null
    : [for (final fact in traits.take(count)) profileTraitName(fact)]
          .join(' · ');

/// What bears the trait out, in one line.
String profileTraitBody(ProfileTraitFact fact) {
  final share = profilePercent(fact.share);
  return switch (fact.trait) {
    ProfileTrait.onAStreak => tr(
      '{count, plural, =1{1 day in a row with music} other{{count} days in a row with music}}',
      {'count': fact.count},
    ),
    ProfileTrait.dailyRitual => tr(
      'Music on {percent} of days since you started',
      {'percent': share},
    ),
    ProfileTrait.marathon => tr('{duration} of music in a single day', {
      'duration': profileDuration(fact.count),
    }),
    ProfileTrait.onTheRise => tr(
      '{percent} more listening than the 30 days before',
      {'percent': share},
    ),
    ProfileTrait.audiophile => tr('{percent} of your listening is Hi-Res', {
      'percent': share,
    }),
    ProfileTrait.losslessPurist => tr(
      '{percent} of your listening is lossless',
      {'percent': share},
    ),
    ProfileTrait.nightOwl => tr('{percent} of your songs play late at night', {
      'percent': share,
    }),
    ProfileTrait.earlyBird => tr(
      '{percent} of your songs play in the morning',
      {'percent': share},
    ),
    ProfileTrait.daytime => tr(
      '{percent} of your songs play in the afternoon',
      {'percent': share},
    ),
    ProfileTrait.sunset => tr('{percent} of your songs play in the evening', {
      'percent': share,
    }),
    ProfileTrait.weekender => tr(
      '{percent} of your listening falls on Saturday and Sunday',
      {'percent': share},
    ),
    ProfileTrait.workday => tr(
      '{percent} of your listening falls on weekdays',
      {'percent': share},
    ),
    ProfileTrait.loyal => tr('{artist} takes {percent} of your listening', {
      'artist': fact.subject,
      'percent': share,
    }),
    ProfileTrait.devotee => tr('{percent} of your listening is {genre}', {
      'percent': share,
      'genre': fact.subject,
    }),
    ProfileTrait.explorer => tr(
      '{count, plural, =1{1 new artist in the last 30 days} other{{count} new artists in the last 30 days}}',
      {'count': fact.count},
    ),
    ProfileTrait.songHunter => tr(
      '{count, plural, =1{1 different song in the last 30 days} other{{count} different songs in the last 30 days}}',
      {'count': fact.count},
    ),
    ProfileTrait.eclectic => tr('{count} genres, the biggest at {percent}', {
      'count': fact.count,
      'percent': share,
    }),
    ProfileTrait.throwback => tr(
      '{percent} of your listening came out before 2000',
      {'percent': share},
    ),
    ProfileTrait.freshEars => tr(
      '{percent} of your listening came out in the last two years',
      {'percent': share},
    ),
    ProfileTrait.onRepeat => tr('{title}, {count} times in one day', {
      'title': fact.subject,
      'count': fact.count,
    }),
    ProfileTrait.patient => tr('{percent} of your songs play without a skip', {
      'percent': share,
    }),
    ProfileTrait.quickSkipper => tr('You skip {percent} of your songs', {
      'percent': share,
    }),
  };
}

String profileQualityName(ProfileQuality tier) => switch (tier) {
  ProfileQuality.hiRes => tr('Hi-Res'),
  ProfileQuality.lossless => tr('Lossless'),
  ProfileQuality.lossy => tr('Lossy'),
};

/// Hi-Res in amber, lossless in blue, lossy in [lossy].
Color profileQualityColor(
  Brightness brightness,
  ProfileQuality tier, {
  required Color lossy,
}) => switch (tier) {
  ProfileQuality.hiRes => HiResSongColors.on(brightness, 3),
  ProfileQuality.lossless => HiResSongColors.on(brightness, 0),
  ProfileQuality.lossy => lossy,
};
