// See lib/third_party/mornye/LICENSE. Changed for NocTune: after Mornye's
// lib/providers/profile_overview_provider.dart, read from the play log.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../third_party/mornye/profile/profile_overview.dart';
import '../playback/autoplay_learning.dart';
import '../rewind/rewind.dart';
import '../settings/settings_controller.dart';

/// Everything the listening record tells about its listener. It is read
/// once, not after each song.
final profileOverviewProvider = FutureProvider.autoDispose<ProfileOverview>((
  ref,
) async {
  final rows = await ref.watch(listeningDaysProvider.future);
  final tracks = await ref.watch(libraryRepositoryProvider).tracks();
  return readProfileOverview(rows, {
    for (final track in tracks) track.id: track,
  }, DateTime.now());
});

/// The hours of the day and how often songs are played through, from the
/// sessions autoplay learns from. Empty while it has learned too little.
final profileRhythmProvider = FutureProvider.autoDispose<ProfileRhythm>((
  ref,
) async {
  final learning = ref.watch(autoplayLearningProvider);
  return learning == null
      ? const ProfileRhythm()
      : ProfileRhythm.of(await learning.taste.readRhythmLog());
});

/// What the record says about the listener, for the Settings profile card.
/// Empty while it is off or says nothing yet.
final profileTraitsProvider =
    FutureProvider.autoDispose<List<ProfileTraitFact>>((ref) async {
      if (!ref.watch(settingsProvider.select((s) => s.recordListening))) {
        return const [];
      }
      final overview = await ref.watch(profileOverviewProvider.future);
      if (overview.allTime.isEmpty) return const [];
      return profileTraits(
        overview,
        rhythm: await ref.watch(profileRhythmProvider.future),
      );
    });
