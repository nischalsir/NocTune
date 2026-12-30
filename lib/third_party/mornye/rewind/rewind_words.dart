// From Mornye (lib/l10n/arb/app_en.arb),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in the folder above. Changed for NocTune:
// only Rewind's words, in English, as plain Dart.

import '../../../core/tr.dart';

const rewindTexts = RewindTexts();

/// What a Rewind says.
class RewindTexts {
  const RewindTexts();

  /// The language the numbers and dates are written in.
  static String get locale => dateLanguage;

  String get appName => tr('NocTune');
  String get tooltipPlay => tr('Play');
  String get homeMixSaveAsPlaylist => tr('Save as playlist');
  String get listeningRewind => tr('Rewind');
  String get listeningRewindAgain => tr('Play it again');
  String get listeningRewindAlbumsLabel => tr('Albums');
  String listeningRewindArtistShare(int percent) =>
      tr('{percent}% of your listening time', {'percent': percent});
  String get listeningRewindArtistsLabel => tr('Artists');
  String get listeningRewindArtistsTitle => tr('Artists on rotation');
  String listeningRewindBiggestMonth(String month) =>
      tr('Your biggest month was {month}', {'month': month});
  String get listeningRewindBiggestMonthLabel => tr('Biggest month');
  String get listeningRewindDaysLabel => tr('Days with music');
  String get listeningRewindEmpty => tr(
    'Not enough listening in this period yet. Play some music and come '
    'back later.',
  );
  String listeningRewindFavoriteDayTitle(String day) =>
      tr('{day} is your day', {'day': day});
  String listeningRewindFirstSongBody(String date) => tr(
    'Your most-played song on your first listening day, {date}',
    {'date': date},
  );
  String get listeningRewindFirstSongTitle => tr('Where your year began');
  String listeningRewindFullDays(int days) => days == 1
      ? tr('About 1 day, day and night')
      : tr('About {days} days, day and night', {'days': days});
  String listeningRewindHours(int hours) => hours == 1
      ? tr("That's about 1 hour of music")
      : tr("That's about {hours} hours of music", {'hours': hours});
  String get listeningRewindIntroTitle => tr('Your Rewind');
  String listeningRewindLastMonths(int months) =>
      tr('Last {months} months', {'months': months});
  String listeningRewindLastWeeks(int weeks) =>
      tr('Last {weeks} weeks', {'weeks': weeks});
  String listeningRewindLess(int percent) =>
      tr('{percent}% less than the period before', {'percent': percent});
  String get listeningRewindLoadError => tr('Could not load your Rewind');
  String listeningRewindLoyalBody(int days) => days == 1
      ? tr('With you on 1 day')
      : tr('With you on {days} different days', {'days': days});
  String get listeningRewindLoyalTitle => tr('Always by your side');
  String get listeningRewindMinutesTitle => tr('You listened for');
  String listeningRewindMinutesUnit(int minutes) =>
      tr('{count, plural, =1{minute} other{minutes}}', {'count': minutes});
  String get listeningRewindMonthsTitle => tr('Month by month');
  String listeningRewindMonthsWord(int months) =>
      tr('{count, plural, =1{month} other{months}}', {'count': months});
  String listeningRewindMore(int percent) =>
      tr('{percent}% more than the period before', {'percent': percent});
  String get listeningRewindMusicOff => tr('Turn music off');
  String get listeningRewindMusicOn => tr('Turn music on');
  String listeningRewindNewArtistsBody(int count) => count == 1
      ? tr('You found 1 new artist')
      : tr('You found {count} new artists', {'count': count});
  String get listeningRewindNext => tr('Next');
  String get listeningRewindOutroTitle => tr("That's your Rewind");
  String get listeningRewindPeakDay => tr('Biggest day');
  String listeningRewindPlays(int plays) =>
      tr('{count, plural, =1{1 play} other{{count} plays}}', {'count': plays});
  String get listeningRewindPrevious => tr('Previous');
  String get listeningRewindReady => tr('Ready to replay');
  String get listeningRewindRecordingOff => tr(
    'Not enough listening in this period yet, and Record listening is off, '
    'so nothing new is added. Turn it on in Listening statistics.',
  );
  String listeningRewindReplayBody(int plays, String date) => tr(
    'You played it {plays} times on {date}',
    {'plays': plays, 'date': date},
  );
  String get listeningRewindReplayTitle => tr("Couldn't stop playing");
  String get listeningRewindRings => tr('One ring for every play');
  String get listeningRewindSame => tr('About the same as the period before');
  String get listeningRewindShare => tr('Share');
  String get listeningRewindShareCard => tr('Share summary card');
  String get listeningRewindShareError => tr('Could not share your Rewind');
  String get listeningRewindShareSlide => tr('Share this slide');
  String listeningRewindSlide(int index, int count) =>
      tr('Slide {index} of {count}', {'index': index, 'count': count});
  String get listeningRewindSongsLabel => tr('Songs');
  String get listeningRewindStreak => tr('Longest streak');
  String listeningRewindStreakDays(int days) =>
      days == 1 ? tr('1 day') : tr('{days} days in a row', {'days': days});
  String listeningRewindThisYear(int year) =>
      tr('{year} so far', {'year': year});
  String get listeningRewindTopAlbumTitle =>
      tr('The album you kept coming back to');
  String get listeningRewindTopArtistTitle => tr('Your top artist');
  String get listeningRewindTopTrackTitle => tr('Your top song');
  String get listeningRewindTracksTitle => tr('Songs on repeat');
  String get listeningRewindWeeksOfMusic => tr('weeks of music');
  String listeningRewindWeeksWord(int weeks) =>
      tr('{count, plural, =1{week} other{weeks}}', {'count': weeks});
  String get listeningRewindYearBanner =>
      tr('Your top artists, songs and moments of the year');
  String get listeningRewindYearEyebrow => tr('Year-end Rewind');
  String get listeningRewindYearHeadline => tr('Your year in music');
  String listeningRewindYearOutroTitle(String year) =>
      tr('That was your {year}', {'year': year});
  String get listeningRewindYearReady => tr('Your year in music is here');
  String listeningRewindYearTitle(String year) =>
      tr('Your {year} in Music', {'year': year});
  String get listeningRewindYearWord => tr('this year');
  String listeningStatsDays(int days) =>
      tr('{count, plural, =1{1 day} other{{count} days}}', {'count': days});
  String listeningStatsHoursMinutes(int hours, int minutes) =>
      tr('{hours} h {minutes} min', {'hours': hours, 'minutes': minutes});
  String listeningStatsMinutes(int minutes) =>
      tr('{minutes} min', {'minutes': minutes});
  String get listeningStatsTopArtists => tr('Top artists');
  String get listeningStatsTopTracks => tr('Top songs');
}
