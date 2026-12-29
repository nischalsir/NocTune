import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/data/repositories/library_repository.dart';
import 'package:noctune/features/playback/like_button.dart';

class _Library extends Fake implements LibraryRepository {
  final saves = <(int, bool)>[];
  Completer<void> answer = Completer();

  @override
  Future<void> setFavorite(int trackId, {required bool favorite}) {
    saves.add((trackId, favorite));
    return answer.future;
  }
}

Track _track(int id, {bool liked = false}) => Track(
  id: id,
  uri: '/music/$id.flac',
  fileName: '$id.flac',
  folder: '/music',
  title: 'Song $id',
  duration: const Duration(minutes: 3),
  sizeBytes: 1,
  isFavorite: liked,
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

void main() {
  late _Library library;
  setUp(() => library = _Library());

  Future<void> show(WidgetTester tester, Track track, {bool still = false}) =>
      tester.pumpWidget(
        ProviderScope(
          overrides: [libraryRepositoryProvider.overrideWithValue(library)],
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: still),
              child: child!,
            ),
            home: Material(child: LikeButton(track: track, iconSize: 28)),
          ),
        ),
      );

  final red = find.byIcon(CupertinoIcons.heart_fill);

  testWidgets('a tap fills the heart at once and springs back to size', (
    tester,
  ) async {
    await show(tester, _track(1));
    expect(red, findsNothing);
    final size = tester.getSize(find.byIcon(CupertinoIcons.heart));

    await tester.tap(find.byType(LikeButton));
    await tester.pump();
    var largest = 0.0;
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 16));
      largest = [
        largest,
        tester.getRect(red).width,
      ].reduce((a, b) => a > b ? a : b);
      // The page is rebuilt with the library's old answer meanwhile.
      if (frame == 5) await show(tester, _track(1));
    }
    expect(largest, greaterThan(size.width * 1.05));
    await tester.pumpAndSettle();

    expect(tester.getRect(red).width, closeTo(size.width, 0.1));
    expect(library.saves, [(1, true)]);
    expect(find.byTooltip('Remove from favourites'), findsOneWidget);

    library.answer.complete();
    await tester.pump();
    await show(tester, _track(1));
    await show(tester, _track(1, liked: true));
    await tester.pumpAndSettle();
    expect(red, findsOneWidget);
  });

  testWidgets('another song shows its own heart without a show', (
    tester,
  ) async {
    await show(tester, _track(1, liked: true));
    expect(red, findsOneWidget);
    await show(tester, _track(2));
    await tester.pump();
    expect(red, findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('reduced motion changes it at once', (tester) async {
    await show(tester, _track(1), still: true);
    await tester.tap(find.byType(LikeButton));
    await tester.pump();
    expect(red, findsOneWidget);
  });
}
