import 'package:flutter/cupertino.dart' show CupertinoTextField;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/core/kept_options.dart';
import 'package:noctune/features/extensions/download_options.dart';
import 'package:noctune/features/settings/pages/files_page.dart';
import 'package:noctune/features/settings/pages/metadata_page.dart';

import 'harness.dart';

void main() {
  late SettingsHarness app;
  setUp(() => app = SettingsHarness());

  KeptOptions options(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first))
          .read(keptOptionsProvider);

  testWidgets('a file name is kept only when its tags are known', (
    tester,
  ) async {
    await app.pump(tester, const FilesPage());
    await tapText(tester, 'Filename Format');
    await tester.enterText(find.byType(CupertinoTextField), '{artist} {nme}');
    await tester.pump();
    expect(find.textContaining('spelled exactly as shown'), findsOneWidget);
    await tapText(tester, 'Save');
    expect(find.byType(CupertinoTextField), findsOneWidget);

    await tester.enterText(find.byType(CupertinoTextField), '{track}. {title}');
    await tester.pump();
    expect(find.textContaining('Example Song.flac'), findsOneWidget);
    await tapText(tester, 'Save');
    expect(find.byType(CupertinoTextField), findsNothing);
    expect(options(tester).of(DownloadOptions.fileName), '{track}. {title}');
  });

  testWidgets('a folder template takes the place of the layouts', (
    tester,
  ) async {
    await app.pump(tester, const FilesPage());
    await tapText(tester, 'Separate Singles Folder');
    expect(options(tester).of(DownloadOptions.separateSingles), isTrue);
    await tapText(tester, 'Custom Folder Structure');
    await tester.enterText(find.byType(CupertinoTextField), '{year}/{album}');
    await tester.pump();
    expect(find.text('2026/Example Album'), findsOneWidget);
    await tapText(tester, 'Save');
    expect(options(tester).of(DownloadOptions.folders), 'custom');
    expect(
      options(tester).of(DownloadOptions.folderTemplate),
      '{year}/{album}',
    );
    expect(options(tester).of(DownloadOptions.separateSingles), isFalse);
  });

  testWidgets('without tags there is nothing to say about them', (
    tester,
  ) async {
    await app.pump(tester, const MetadataPage());
    expect(find.text('Artist Tag Mode').hitTestable(), findsOneWidget);
    await tapText(tester, 'Embed Metadata');
    expect(options(tester).of(DownloadOptions.embed), isFalse);
    expect(find.text('Artist Tag Mode').hitTestable(), findsNothing);
  });

  testWidgets('one tag is left out and put back', (tester) async {
    await app.pump(tester, const MetadataPage());
    await reveal(tester, find.text('Composer'));
    await tapText(tester, 'Composer');
    expect(options(tester).of(DownloadOptions.leftOutTags), 'composer');
    await tapText(tester, 'Composer');
    expect(options(tester).of(DownloadOptions.leftOutTags), '');
  });

  testWidgets('names are joined with what was typed', (tester) async {
    await app.pump(tester, const MetadataSeparatorsPage());
    await tapText(tester, 'Artist');
    await tapText(tester, 'Custom separator');
    await tester.enterText(find.byType(CupertinoTextField), ' + ');
    await tester.pump();
    expect(find.text('Artist A + Artist B'), findsOneWidget);
    await tapText(tester, 'Save');
    expect(options(tester).of(DownloadOptions.artistSeparator), ' + ');
    expect(find.text('Artist A + Artist B'), findsOneWidget);
  });
}
