import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/tags/tag_editor.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/data/models/track.dart';
import 'package:noctune/features/library/song_files.dart';
import 'package:noctune/features/library/song_info_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Files extends Fake implements SongFiles {
  bool allowed = true;
  final edits = <TagEdit>[];

  @override
  Future<bool> mayChange(List<Track> tracks) async => allowed;

  @override
  Future<Track> change(Track track, TagEdit edit) async {
    edits.add(edit);
    return track;
  }
}

final _song = Track(
  id: 7,
  uri: '/music/a.flac',
  fileName: 'a.flac',
  folder: '/music',
  title: 'Low Tide',
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

Future<_Files> _open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(390, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final files = _Files();
  SharedPreferences.setMockInitialValues({});
  final preferences = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
      child: MaterialApp(
        theme: buildNocTheme(Brightness.dark, NocAccent.red),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  body: SongInfoForm(
                    track: _song,
                    written: const {
                      TagField.title: 'Low Tide',
                      TagField.trackNumber: '3/12',
                      TagField.artist: 'Marlowe',
                    },
                    files: files,
                    controller: ScrollController(),
                  ),
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return files;
}

void main() {
  testWidgets('only what was changed is saved', (tester) async {
    final files = await _open(tester);
    expect(find.text('3'), findsOneWidget);
    // Nothing to save yet.
    await tester.tap(find.text('Save'));
    expect(files.edits, isEmpty);

    await tester.enterText(find.bySemanticsLabel('Title').last, ' High Tide ');
    await tester.enterText(find.bySemanticsLabel('Artist').last, '');
    await tester.enterText(find.bySemanticsLabel('Track no.').last, '07');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(files.edits.single.fields, {
      TagField.title: 'High Tide',
      TagField.artist: '',
      TagField.trackNumber: '7',
    });
    expect(files.edits.single.cover, isNull);
    expect(find.byType(SongInfoForm), findsNothing);
  });

  testWidgets('a no to the phone keeps the changes on screen', (tester) async {
    final files = await _open(tester)
      ..allowed = false;
    await tester.enterText(find.bySemanticsLabel('Title').last, 'High Tide');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(files.edits, isEmpty);
    expect(find.text('High Tide'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
  });

  testWidgets('leaving with changes asks first', (tester) async {
    await _open(tester);
    await tester.enterText(find.bySemanticsLabel('Title').last, 'High Tide');
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard changes?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(SongInfoForm), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byType(SongInfoForm), findsNothing);
  });
}
