import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/features/profile/profile_card.dart';
import 'package:noctune/features/profile/user_profile.dart';
import 'package:noctune/third_party/mornye/profile/profile_edit_page.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

Future<Uint8List> _picture(int width, int height) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(Colors.teal, BlendMode.src);
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

void main() {
  late Directory folder;
  late SharedPreferences preferences;

  setUp(() async {
    folder = Directory.systemTemp.createTempSync('noctune_profile');
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
  });
  tearDown(() => folder.deleteSync(recursive: true));

  ProviderContainer container() => ProviderContainer.test(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(preferences),
      appPathsProvider.overrideWithValue((
        artworkDir: folder.path,
        musicDir: folder.path,
        coverDir: p.join(folder.path, 'covers'),
      )),
    ],
  );

  testWidgets('a name and a picture are kept, and replaced cleanly', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final first = container();
      expect(first.read(userProfileProvider), (
        name: '',
        photoPath: null,
        shape: null,
      ));
      final edit = first.read(userProfileProvider.notifier);
      await edit.save(name: '  Asha ', photo: await _picture(8, 8));

      // The next launch reads the same.
      final again = container().read(userProfileProvider);
      expect(again.name, 'Asha');
      expect(File(again.photoPath!).existsSync(), isTrue);

      await edit.save(name: 'Asha', photo: await _picture(9, 9));
      expect(File(again.photoPath!).existsSync(), isFalse);
      final latest = first.read(userProfileProvider).photoPath!;
      await edit.save(name: 'Asha', removePhoto: true);
      expect(File(latest).existsSync(), isFalse);
      expect(container().read(userProfileProvider).photoPath, isNull);
    });
  });

  testWidgets('a large picture is made small, and a broken one refused', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final small = await prepareProfilePhoto(await _picture(1600, 800));
      final frame = await (await ui.instantiateImageCodec(small))
          .getNextFrame();
      expect((frame.image.width, frame.image.height), (512, 256));
      await expectLater(
        prepareProfilePhoto(Uint8List.fromList([1, 2, 3])),
        throwsException,
      );
    });
  });

  testWidgets('the card in Settings edits the name', (tester) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container(),
        child: MaterialApp(
          theme: buildNocTheme(Brightness.dark, NocAccent.red),
          home: const Scaffold(body: ProfileCard()),
        ),
      ),
    );
    await tester.tap(find.text('Set up your profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Asha');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.byType(ProfileEditPage), findsNothing);
    expect(find.text('Asha'), findsWidgets);
  });
}
