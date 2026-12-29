// From Mornye (lib/l10n/arb/app_en.arb),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in the folder above. Changed for NocTune:
// only Rewind's words, in English, as plain Dart.

const rewindTexts = RewindTexts();

/// What a Rewind says.
class RewindTexts {
  const RewindTexts();

  /// The language the numbers and dates are written in.
  // The one locale intl knows without loading its data first.
  static const locale = 'en_US';

  String get appName => 'NocTune';
  String get tooltipPlay => 'Play';
  String get homeMixSaveAsPlaylist => 'Save as playlist';
  String get listeningRewind => 'Rewind';
  String get listeningRewindAgain => 'Play it again';
  String get listeningRewindAlbumsLabel => 'Albums';
  String listeningRewindArtistShare(int percent) =>
      '$percent% of your listening time';
  String get listeningRewindArtistsLabel => 'Artists';
  String get listeningRewindArtistsTitle => 'Artists on rotation';
  String listeningRewindBiggestMonth(String month) =>
      'Your biggest month was $month';
  String get listeningRewindBiggestMonthLabel => 'Biggest month';
  String get listeningRewindDaysLabel => 'Days with music';
  String get listeningRewindEmpty =>
      'Not enough listening in this period yet. Play some music and come '
      'back later.';
  String listeningRewindFavoriteDayTitle(String day) => '$day is your day';
  String listeningRewindFirstSongBody(String date) =>
      'Your most-played song on your first listening day, $date';
  String get listeningRewindFirstSongTitle => 'Where your year began';
  String listeningRewindFullDays(int days) => days == 1
      ? 'About 1 day, day and night'
      : 'About $days days, day and night';
  String listeningRewindHours(int hours) => hours == 1
      ? "That's about 1 hour of music"
      : "That's about $hours hours of music";
  String get listeningRewindIntroTitle => 'Your Rewind';
  String listeningRewindLastMonths(int months) => 'Last $months months';
  String listeningRewindLastWeeks(int weeks) => 'Last $weeks weeks';
  String listeningRewindLess(int percent) =>
      '$percent% less than the period before';
  String get listeningRewindLoadError => 'Could not load your Rewind';
  String listeningRewindLoyalBody(int days) =>
      days == 1 ? 'With you on 1 day' : 'With you on $days different days';
  String get listeningRewindLoyalTitle => 'Always by your side';
  String get listeningRewindMinutesTitle => 'You listened for';
  String listeningRewindMinutesUnit(int minutes) =>
      minutes == 1 ? 'minute' : 'minutes';
  String get listeningRewindMonthsTitle => 'Month by month';
  String listeningRewindMonthsWord(int months) =>
      months == 1 ? 'month' : 'months';
  String listeningRewindMore(int percent) =>
      '$percent% more than the period before';
  String get listeningRewindMusicOff => 'Turn music off';
  String get listeningRewindMusicOn => 'Turn music on';
  String listeningRewindNewArtistsBody(int count) =>
      count == 1 ? 'You found 1 new artist' : 'You found $count new artists';
  String get listeningRewindNext => 'Next';
  String get listeningRewindOutroTitle => "That's your Rewind";
  String get listeningRewindPeakDay => 'Biggest day';
  String listeningRewindPlays(int plays) =>
      plays == 1 ? '1 play' : '$plays plays';
  String get listeningRewindPrevious => 'Previous';
  String get listeningRewindReady => 'Ready to replay';
  String get listeningRewindRecordingOff =>
      'Not enough listening in this period yet, and Record listening is off, '
      'so nothing new is added. Turn it on in Listening statistics.';
  String listeningRewindReplayBody(int plays, String date) =>
      'You played it $plays times on $date';
  String get listeningRewindReplayTitle => "Couldn't stop playing";
  String get listeningRewindRings => 'One ring for every play';
  String get listeningRewindSame => 'About the same as the period before';
  String get listeningRewindShare => 'Share';
  String get listeningRewindShareCard => 'Share summary card';
  String get listeningRewindShareError => 'Could not share your Rewind';
  String get listeningRewindShareSlide => 'Share this slide';
  String listeningRewindSlide(int index, int count) => 'Slide $index of $count';
  String get listeningRewindSongsLabel => 'Songs';
  String get listeningRewindStreak => 'Longest streak';
  String listeningRewindStreakDays(int days) =>
      days == 1 ? '1 day' : '$days days in a row';
  String listeningRewindThisYear(int year) => '$year so far';
  String get listeningRewindTopAlbumTitle =>
      'The album you kept coming back to';
  String get listeningRewindTopArtistTitle => 'Your top artist';
  String get listeningRewindTopTrackTitle => 'Your top song';
  String get listeningRewindTracksTitle => 'Songs on repeat';
  String get listeningRewindWeeksOfMusic => 'weeks of music';
  String listeningRewindWeeksWord(int weeks) => weeks == 1 ? 'week' : 'weeks';
  String get listeningRewindYearBanner =>
      'Your top artists, songs and moments of the year';
  String get listeningRewindYearEyebrow => 'Year-end Rewind';
  String get listeningRewindYearHeadline => 'Your year in music';
  String listeningRewindYearOutroTitle(String year) => 'That was your $year';
  String get listeningRewindYearReady => 'Your year in music is here';
  String listeningRewindYearTitle(String year) => 'Your $year in Music';
  String get listeningRewindYearWord => 'this year';
  String listeningStatsDays(int days) => '$days days';
  String listeningStatsHoursMinutes(int hours, int minutes) =>
      '$hours h $minutes min';
  String listeningStatsMinutes(int minutes) => '$minutes min';
  String get listeningStatsTopArtists => 'Top artists';
  String get listeningStatsTopTracks => 'Top songs';
}
