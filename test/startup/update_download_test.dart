import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/features/startup/update_dialog.dart';
import 'package:noctune/features/startup/update_service.dart';
import 'package:noctune/third_party/mornye/apk_downloader.dart';
import 'package:noctune/third_party/mornye/material/material_look_theme.dart';
import 'package:noctune/third_party/mornye/material/release_notes_page.dart';
import 'package:noctune/third_party/mornye/material/update_sheet.dart';
import 'package:noctune/third_party/mornye/update_download.dart';

const _mb = 1024 * 1024;
const _notes =
    '### Added\n- **Radio**: Stations from your country.\n'
    '- **Rewind**: Your year in songs.\n### Fixed\n- Covers load again\n';

UpdatePrompt _prompt({bool required = false, bool apk = true}) => UpdatePrompt(
  installed: const AppVersion(2, 4, 1),
  required: required,
  release: ReleaseInfo(
    version: const AppVersion(9, 0, 0),
    url: Uri.parse('https://github.com/a/b'),
    text: _notes,
    apk: apk
        ? (
            url: Uri.parse('https://github.com/app.apk'),
            size: 100 * _mb,
            sha256: null,
          )
        : null,
    history: const [
      (version: AppVersion(9, 0, 0), text: _notes),
      (version: AppVersion(8, 9, 0), text: '- Playlists as pockets'),
      (version: AppVersion(2, 4, 1), text: '- Old'),
    ],
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final download = UpdateDownload.instance;

  group('the file', () {
    late Directory folder;
    setUp(
      () async =>
          folder = await Directory.systemTemp.createTemp('noctune-update-'),
    );
    tearDown(() => folder.delete(recursive: true));

    final payload = [0x50, 0x4b, 3, 4, for (var i = 0; i < 64; i++) i];

    Future<String?> get(http.Client client, {String? sha}) =>
        ApkDownloader.downloadApk(
          url: 'https://github.com/app.apk',
          version: '9.0.0',
          expectedSha256: sha,
          client: client,
          downloadDirectory: folder,
        );

    test('goes on from what an earlier try left, and is checked', () async {
      final path = '${folder.path}${Platform.pathSeparator}NocTune-9.0.0.apk';
      await File('$path.part').writeAsBytes(payload.sublist(0, 12));
      await File(
        '$path.part.json',
      ).writeAsString('{"url":"https://github.com/app.apk","etag":"\\"1\\""}');
      final client = MockClient((request) async {
        expect(request.headers['range'], 'bytes=12-');
        return http.Response.bytes(
          payload.sublist(12),
          206,
          headers: {'content-range': 'bytes 12-67/68'},
        );
      });
      final sha = '${sha256.convert(payload)}';
      expect(await get(client, sha: sha), path);
      expect(await File(path).readAsBytes(), payload);

      // Whole already, it is not asked for again.
      expect(await get(MockClient((_) => fail('asked again')), sha: sha), path);
    });

    test('is thrown away when it is not what the release says', () async {
      final client = MockClient((_) async => http.Response.bytes(payload, 200));
      expect(await get(client, sha: 'a' * 64), isNull);
      expect(await folder.list().toList(), isEmpty);
    });
  });

  for (final material in [true, false]) {
    final look = material ? 'Material' : 'Glass';

    // In a record, as a future on its own would be waited for.
    Future<({Future<UpdateChoice?> answer})> show(
      WidgetTester tester,
      UpdatePrompt prompt,
    ) async {
      tester.view.physicalSize = const Size(400, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(() => download.debugSet(null, UpdatePhase.offer));
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: material
                ? MaterialLookTheme.build(
                    Brightness.dark,
                    wallpaper: null,
                    seed: Colors.red,
                    pureBlack: false,
                    softLight: false,
                    fontFamily: null,
                  )
                : buildNocTheme(Brightness.dark, NocAccent.red),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
            home: const Scaffold(),
          ),
        ),
      );
      // Else it is looked for on the disk first.
      download.debugSet(prompt.release, UpdatePhase.failed);
      final answer = showUpdateDialog(
        tester.element(find.byType(Scaffold)),
        prompt,
      );
      await tester.pumpAndSettle();
      download.debugSet(null, UpdatePhase.offer);
      await tester.pumpAndSettle();
      return (answer: answer);
    }

    group(look, () {
      testWidgets('tells what is new and goes with an answer', (tester) async {
        final shown = await show(tester, _prompt());
        expect(find.byType(UpdateSheet), material ? findsOne : findsNothing);
        expect(find.byType(UpdateDialog), material ? findsNothing : findsOne);
        expect(find.textContaining('Radio'), findsOneWidget);
        if (material) {
          expect(find.textContaining('100 MB'), findsOneWidget);
          await tester.tap(find.textContaining('See all 3'));
          await tester.pumpAndSettle();
          expect(find.byType(ReleaseNotesPage), findsOneWidget);
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        }
        await tester.tap(find.text('Later'));
        await tester.pumpAndSettle();
        expect(await shown.answer, UpdateChoice.later);
      });

      testWidgets('a download goes on without it', (tester) async {
        final prompt = _prompt();
        final shown = await show(tester, prompt);
        download.debugSet(
          prompt.release,
          UpdatePhase.downloading,
          received: 25 * _mb,
          total: 100 * _mb,
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('25 of 100 MB'), findsOneWidget);
        await tester.tap(find.text('Run in Background'));
        await tester.pumpAndSettle();
        expect(await shown.answer, UpdateChoice.updateNow);
        expect(
          download.phaseOf(prompt.release.version),
          UpdatePhase.downloading,
        );
      });

      testWidgets('a required one offers only the update', (tester) async {
        await show(tester, _prompt(required: true));
        expect(find.text('Later'), findsNothing);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(
          find.byType(material ? UpdateSheet : UpdateDialog),
          findsOneWidget,
        );
      });
    });
  }
}
