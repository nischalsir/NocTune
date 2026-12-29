import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/app/device_profile.dart';
import 'package:noctune/app/providers.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/widgets/frosted.dart';
import 'package:noctune/features/settings/settings_controller.dart';
import 'package:noctune/third_party/spotiflac/runtime_profile_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Widget page({required bool light}) => ProviderScope(
    overrides: [lowEndDeviceProvider.overrideWithValue(light)],
    child: MaterialApp(
      theme: buildNocTheme(Brightness.dark, NocAccent.red),
      home: const Scaffold(
        body: Frosted(blurBackdrop: true, child: Text('pill')),
      ),
    ),
  );

  testWidgets('full effects blur behind glass', (tester) async {
    await tester.pumpWidget(page(light: false));

    expect(find.byType(BackdropFilter), findsOneWidget);
  });

  testWidgets('lighter effects blur nothing', (tester) async {
    await tester.pumpWidget(page(light: true));

    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text('pill'), findsOneWidget);
  });

  group('lightEffectsProvider', () {
    Future<ProviderContainer> container(
      Map<String, Object> stored, {
      DeviceTier tier = DeviceTier.high,
    }) async {
      SharedPreferences.setMockInitialValues(stored);
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          deviceTierProvider.overrideWithBuild((ref, _) => tier),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('follows the device until the user chooses', () async {
      expect(
        (await container({}, tier: DeviceTier.low)).read(lightEffectsProvider),
        isTrue,
      );
      expect(
        (await container(
          {},
          tier: DeviceTier.standard,
        )).read(lightEffectsProvider),
        isFalse,
      );
    });

    test('the choice in Settings wins either way', () async {
      final low = await container({}, tier: DeviceTier.low);
      low.read(settingsProvider.notifier).setLightEffects(false);
      expect(low.read(lightEffectsProvider), isFalse);

      final high = await container({}, tier: DeviceTier.high);
      high.read(settingsProvider.notifier).setLightEffects(true);
      expect(high.read(lightEffectsProvider), isTrue);
    });
  });
}
