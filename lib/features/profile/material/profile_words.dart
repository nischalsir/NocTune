// From Mornye (lib/screens/settings/profile/profile_words.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in lib/third_party/mornye. Changed for NocTune:
// its own names and imports.

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/tr.dart';
import 'profile_figures.dart';
import '../../../third_party/mornye/profile/profile_overview.dart';
import '../../../third_party/mornye/profile/profile_words.dart';

/// Two lines about the listener: what they are, and what bears it out.
@immutable
class ProfileLine {
  const ProfileLine(this.icon, this.title, this.note);

  final IconData icon;
  final String title;
  final String note;
}

/// The words of the profile, worked out from the same numbers as its ring.
class ProfileWords {
  ProfileWords(
    this.context, {
    required this.overview,
    required this.rhythm,
    required this.figures,
    required this.now,
  }) : _locale = dateLanguage;

  final BuildContext context;
  final ProfileOverview overview;
  final ProfileRhythm? rhythm;
  final ProfileFigures figures;
  final DateTime now;
  final String _locale;
  // The headline, the ring slider and the note measurement read the same
  // figures. Keep their words only for this snapshot and locale.
  final _lines = <(ProfileFace, int), ProfileLine>{};
  late final _hours = DateFormat.j(_locale);
  late final _days = DateFormat.EEEE(_locale);
  late final _initials = DateFormat.EEEEE(_locale);
  late final _monthDay = DateFormat.MMMEd(_locale);
  late final _percentages = NumberFormat.percentPattern(_locale);

  static TextStyle titleStyle(ThemeData theme) =>
      theme.textTheme.titleLarge!.copyWith(
        fontSize: 21,
        height: 1.25,
        fontWeight: FontWeight.w700,
        color: theme.colorScheme.primary,
      );

  static TextStyle noteStyle(ThemeData theme) =>
      theme.textTheme.bodyLarge!.copyWith(
        fontSize: 15.5,
        height: 1.32,
        letterSpacing: 0,
        color: theme.colorScheme.onSurfaceVariant,
      );

  /// How many lines the longest of [notes] takes in [width], two at most.
  static int noteLines(
    BuildContext context,
    Iterable<String> notes,
    double width, {
    required double textScale,
  }) {
    final style = noteStyle(Theme.of(context));
    for (final note in notes) {
      final line = TextPainter(
        text: TextSpan(text: note, style: style),
        textDirection: Directionality.of(context),
        textScaler: TextScaler.linear(textScale),
      )..layout();
      final wraps = line.width > width;
      line.dispose();
      if (wraps) return 2;
    }
    return 1;
  }

  String _percent(double share) => _percentages.format(share);

  String _time(int milliseconds) => profileDuration(milliseconds);

  static IconData faceIcon(ProfileFace face) => switch (face) {
    ProfileFace.day => Icons.schedule,
    ProfileFace.week => Icons.calendar_view_week_outlined,
    ProfileFace.month => Icons.local_fire_department_outlined,
    ProfileFace.genres => Icons.music_note_outlined,
    ProfileFace.decades => Icons.history,
    ProfileFace.sound => Icons.graphic_eq,
  };

  static String faceName(ProfileFace face) => switch (face) {
    ProfileFace.day => tr('Day'),
    ProfileFace.week => tr('Week'),
    ProfileFace.month => tr('{count, plural, =1{1 day} other{{count} days}}', {
      'count': ProfileHabits.recentDays,
    }),
    ProfileFace.genres => tr('Genres'),
    ProfileFace.decades => tr('Decades'),
    ProfileFace.sound => tr('Sound'),
  };

  /// What [face] says about the listener.
  ProfileLine headline(ProfileFace face) =>
      _lines[(face, -1)] ??= switch (face) {
        ProfileFace.day => _day(),
        ProfileFace.week => _week(),
        ProfileFace.month => _month(),
        ProfileFace.genres => _genres(),
        ProfileFace.decades => _decades(),
        ProfileFace.sound => _sound(),
      };

  ProfileLine _trait(
    ProfileTrait trait, {
    double share = 0,
    int count = 0,
    String subject = '',
    String? title,
  }) {
    final fact = (trait: trait, share: share, count: count, subject: subject);
    return ProfileLine(
      profileTraitIcon(trait),
      title ?? profileTraitName(fact),
      profileTraitBody(fact),
    );
  }

  ProfileLine _day() {
    final rhythm = this.rhythm!;
    final part = rhythm.daypart!;
    final share = rhythm.dayparts[part]! / rhythm.playedThrough;
    // The same measure as [profileTraits]; under it the part is only named.
    final (trait, from, name) = switch (part) {
      ProfileDaypart.night => (ProfileTrait.nightOwl, .35, tr('Night')),
      ProfileDaypart.morning => (ProfileTrait.earlyBird, .35, tr('Morning')),
      ProfileDaypart.afternoon => (ProfileTrait.daytime, .45, tr('Afternoon')),
      ProfileDaypart.evening => (ProfileTrait.sunset, .45, tr('Evening')),
    };
    return _trait(trait, share: share, title: share < from ? name : null);
  }

  ProfileLine _week() {
    final days = overview.habits.weekdays;
    final total = days.fold(0, (sum, time) => sum + time);
    final weekend = (days[5] + days[6]) / total;
    switch (weekendLeads(days)) {
      case true:
        return _trait(ProfileTrait.weekender, share: weekend);
      case false:
        return _trait(ProfileTrait.workday, share: 1 - weekend);
      case null:
        final most = [for (var day = 0; day < 7; day++) day]
            .reduce((a, b) => days[b] > days[a] ? b : a);
        return ProfileLine(
          Icons.calendar_view_week_outlined,
          tr('{day} is your day', {'day': _weekday(most)}),
          _part(_time(days[most]), days[most] / total),
        );
    }
  }

  ProfileLine _month() {
    final streak = overview.habits.currentStreak;
    final time = _time(overview.month.summary.milliseconds);
    final change = overview.month.changePercent;
    return ProfileLine(
      Icons.local_fire_department_outlined,
      streak > 1
          ? tr('{days, plural, =1{1 day} other{{days} days in a row}}', {
              'days': streak,
            })
          : tr('Last 30 days'),
      [
        time,
        if (change == null) ...[
          if (streak > 1) tr('Last 30 days'),
        ] else if (change > 0)
          tr('{percent}% more than the period before', {'percent': change})
        else if (change < 0)
          tr('{percent}% less than the period before', {'percent': -change})
        else
          tr('About the same as the period before'),
      ].join(' · '),
    );
  }

  ProfileLine _genres() {
    final genres = overview.genres;
    final first = genres.first;
    final share = first.milliseconds / overview.genreMilliseconds;
    if (genres.length == 1) {
      return _trait(ProfileTrait.devotee, share: share, subject: first.name);
    }
    // Far enough ahead of the next one to stand for the listener.
    final leads =
        share >= .25 && first.milliseconds * 2 >= genres[1].milliseconds * 3;
    final names = genres.take(3).map((genre) => genre.name).join(', ');
    return leads || genres.length < 5
        ? ProfileLine(
            Icons.favorite_outline,
            tr('{genre} at heart', {'genre': first.name}),
            tr('A mix of {genres}', {'genres': names}),
          )
        : _trait(ProfileTrait.eclectic, share: share, count: genres.length);
  }

  ProfileLine _decades() {
    final sound = overview.sound;
    final old = sound.before(2000);
    final fresh = sound.recentMilliseconds / sound.decadeMilliseconds;
    if (old >= .4) return _trait(ProfileTrait.throwback, share: old);
    if (fresh >= .4) return _trait(ProfileTrait.freshEars, share: fresh);
    final era = sound.era!.decade;
    final title = tr('Mostly the {decade}', {'decade': _decade(era)});
    // The note that belongs to the decade, unless it had nothing to tell.
    final news = era >= now.year - now.year % 10 && fresh >= .01;
    return old >= .01 && !news
        ? _trait(ProfileTrait.throwback, share: old, title: title)
        : _trait(ProfileTrait.freshEars, share: fresh, title: title);
  }

  ProfileLine _sound() {
    final sound = overview.sound;
    final hiRes = sound.share(ProfileQuality.hiRes);
    final lossless = hiRes + sound.share(ProfileQuality.lossless);
    final format = sound.formats.firstOrNull?.name;
    final most = ProfileQuality.values.reduce(
      (a, b) => sound.share(b) > sound.share(a) ? b : a,
    );
    final line = hiRes >= .5
        ? _trait(ProfileTrait.audiophile, share: hiRes)
        : _trait(
            ProfileTrait.losslessPurist,
            share: lossless,
            title: lossless >= .95 ? null : profileQualityName(most),
          );
    return ProfileLine(line.icon, line.title, [line.note, ?format].join(' · '));
  }

  /// What slice [index] of [face] stands for.
  ProfileLine slice(ProfileFace face, int index) =>
      _lines[(face, index)] ??= _slice(face, index);

  ProfileLine _slice(ProfileFace face, int index) {
    final slices = figures.slices[face]!;
    final slice = slices[index];
    final total = switch (face) {
      ProfileFace.genres => overview.genreMilliseconds,
      _ => slices.fold(0, (sum, slice) => sum + slice.amount),
    };
    final share = total == 0 ? 0.0 : slice.amount / total;
    final icon = faceIcon(face);
    switch (face) {
      case ProfileFace.day:
        return ProfileLine(
          icon,
          _hours.format(DateTime(2000, 1, 1, index)),
          _part(
            tr('{plays, plural, =1{1 play} other{{plays} plays}}', {
              'plays': slice.amount,
            }),
            share,
          ),
        );
      case ProfileFace.week:
        return ProfileLine(
          icon,
          _weekday(index),
          _part(_time(slice.amount), share),
        );
      case ProfileFace.month:
        final day = DateTime(
          now.year,
          now.month,
          now.day - (slices.length - 1 - index),
        );
        return ProfileLine(
          icon,
          _monthDay.format(day),
          slice.amount == 0 ? tr('A quiet day') : _time(slice.amount),
        );
      case ProfileFace.genres:
        // Songs of several genres count under each, so the rest of them has
        // no share that adds up.
        return ProfileLine(
          icon,
          slice.name ?? tr('Other'),
          slice.name == null
              ? _time(slice.amount)
              : _part(_time(slice.amount), share),
        );
      case ProfileFace.decades:
        return ProfileLine(
          icon,
          _decade(figures.decades[index]),
          _part(_time(slice.amount), share),
        );
      case ProfileFace.sound:
        return ProfileLine(
          icon,
          profileQualityName(ProfileQuality.values[index]),
          _part(_time(slice.amount), share),
        );
    }
  }

  /// The names around the ring, one for each of [RingLayout.labels].
  String ringName(ProfileFace face, int slice) => switch (face) {
    ProfileFace.day => _hours.format(DateTime(2000, 1, 1, slice)),
    ProfileFace.week => _initials.format(DateTime(2024, 1, 1 + slice)),
    ProfileFace.decades => _decade(figures.decades[slice]),
    _ => '',
  };

  String _part(String amount, double share) => tr(
    '{amount}, {percent} of your listening',
    {'amount': amount, 'percent': _percent(share)},
  );

  /// The first of January 2024 was a Monday.
  String _weekday(int day) => _days.format(DateTime(2024, 1, 1 + day));

  String _decade(int decade) => tr('{decade}s', {'decade': '$decade'});
}
