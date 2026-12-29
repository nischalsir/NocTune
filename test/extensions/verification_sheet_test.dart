import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/core/theme/noc_palette.dart';
import 'package:noctune/core/theme/noc_theme.dart';
import 'package:noctune/features/extensions/extension_channel.dart';
import 'package:noctune/features/extensions/extension_controller.dart';
import 'package:noctune/features/extensions/extension_models.dart';
import 'package:noctune/features/extensions/verification_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeVerificationChannel extends ExtensionChannel {
  _FakeVerificationChannel({
    this.grantResults = const [(success: true, error: null)],
    this.pending = const {},
    this.downloadFailuresBeforeSuccess = 0,
  });

  final List<({bool success, String? error})> grantResults;
  final Map<String, String?> pending;
  int downloadFailuresBeforeSuccess;
  int downloadCalls = 0;
  final List<String> completedGrants = [];
  final StreamController<String> callbackController =
      StreamController<String>.broadcast();

  @override
  bool get isSupported => true;

  @override
  Stream<String> get sessionGrantCallbacks => callbackController.stream;

  @override
  Future<List<InstalledExtension>> init({required String musicDir}) async =>
      const [];

  @override
  Future<List<InstalledExtension>> list() async => const [];

  @override
  Future<Map<String, String?>> pendingVerification({
    String? extensionId,
  }) async => pending;

  @override
  Future<({bool success, String? error})> completeGrantResult(
    String extensionId,
    String grant,
  ) async {
    completedGrants.add('$extensionId:$grant');
    final index = completedGrants.length - 1;
    return index < grantResults.length ? grantResults[index] : grantResults.last;
  }

  @override
  Future<String?> download(
    ExtensionTrackResult track, {
    required String musicDir,
    String? providerId,
    String? quality,
  }) async {
    downloadCalls++;
    if (downloadCalls <= downloadFailuresBeforeSuccess) {
      throw PlatformException(
        code: 'VERIFY_REQUIRED',
        message: 'Tidal needs verification',
      );
    }
    return '$musicDir/song.flac';
  }

  Future<void> dispose() => callbackController.close();
}

void main() {
  test('isSafeVerificationUrl accepts only clean HTTPS URLs', () {
    expect(
      isSafeVerificationUrl(Uri.parse('https://api.zarz.moe/v2/challenge')),
      isTrue,
    );
    expect(
      isSafeVerificationUrl(Uri.parse('http://api.zarz.moe/v2/challenge')),
      isFalse,
    );
    expect(
      isSafeVerificationUrl(Uri.parse('https://user:pass@api.zarz.moe/v2')),
      isFalse,
    );
    expect(isSafeVerificationUrl(Uri.parse('noctune://session-grant')), isFalse);
  });

  test('parseVerificationGrant handles callbacks, snippets, and tokens', () {
    expect(
      parseVerificationGrant(
        'noctune://session-grant?cb_version=v2grant&state=s1&grant=gr_abc1234567890',
        expectedState: 's1',
      ),
      (grant: 'gr_abc1234567890', error: null),
    );
    expect(
      parseVerificationGrant(
        'noctune://session-grant?state=wrong&grant=gr_abc1234567890',
        expectedState: 's1',
      ).grant,
      isNull,
    );
    expect(
      parseVerificationGrant('grant=gr_fallback%5F12345', expectedState: 's1'),
      (grant: 'gr_fallback_12345', error: null),
    );
    expect(
      parseVerificationGrant('code=abc_1234567890'),
      (grant: 'abc_1234567890', error: null),
    );
    expect(
      parseVerificationGrant('gr_baretoken12345678'),
      (grant: 'gr_baretoken12345678', error: null),
    );
    expect(parseVerificationGrant('   ').grant, isNull);
    expect(parseVerificationGrant('not a valid token').grant, isNull);
  });

  testWidgets('manual paste exchanges grant, shows errors, and closes on ok', (
    tester,
  ) async {
    final navKey = GlobalKey<NavigatorState>();
    final channel = _FakeVerificationChannel(
      grantResults: const [
        (success: false, error: 'Verification exchange failed (HTTP 400)'),
        (success: true, error: null),
      ],
    );
    addTearDown(channel.dispose);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          navigatorKey: navKey,
          theme: buildNocTheme(Brightness.dark, NocAccent.red),
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      ),
    );

    final resultFuture = showExtensionVerification(
      navKey,
      extensionId: 'tidal-web',
      providerName: 'Tidal',
      authUrl: 'https://api.zarz.moe/v2/challenge?id=chl_1&state=s1',
      expectedState: 's1',
      channel: channel,
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'grant=gr_firsttoken12345');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(find.text('Verification exchange failed (HTTP 400)'), findsOneWidget);
    expect(find.text('Verify Tidal'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'grant=gr_secondtoken1234');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(await resultFuture, isTrue);
    expect(channel.completedGrants, [
      'tidal-web:gr_firsttoken12345',
      'tidal-web:gr_secondtoken1234',
    ]);
  });

  testWidgets('deep-link grant callback completes and dismisses dialog', (
    tester,
  ) async {
    final navKey = GlobalKey<NavigatorState>();
    final channel = _FakeVerificationChannel();
    addTearDown(channel.dispose);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          navigatorKey: navKey,
          theme: buildNocTheme(Brightness.dark, NocAccent.red),
          home: const Scaffold(body: SizedBox.shrink()),
        ),
      ),
    );

    final resultFuture = showExtensionVerification(
      navKey,
      extensionId: 'tidal-web',
      providerName: 'Tidal',
      authUrl: 'https://api.zarz.moe/v2/challenge?id=chl_1&state=s1',
      expectedState: 's1',
      channel: channel,
    );
    await tester.pumpAndSettle();

    channel.callbackController.add(
      'noctune://session-grant?cb_version=v2grant&state=s1&grant=gr_deeplink12345',
    );
    await tester.pumpAndSettle();

    expect(await resultFuture, isTrue);
    expect(channel.completedGrants, ['tidal-web:gr_deeplink12345']);
  });

  test('downloadTrack retries once after VERIFY_REQUIRED succeeds', () async {
    SharedPreferences.setMockInitialValues({});
    final channel = _FakeVerificationChannel(
      downloadFailuresBeforeSuccess: 1,
      pending: const {'extensionId': 'tidal-web', 'authUrl': 'https://api.zarz.moe/v2/challenge?id=chl_1'},
    );
    addTearDown(channel.dispose);

    String? verifiedExt;
    final container = ProviderContainer(
      overrides: [
        extensionChannelProvider.overrideWithValue(channel),
        extensionVerificationHandlerProvider.overrideWithValue((id, name) async {
          verifiedExt = id;
          return true;
        }),
      ],
    );
    addTearDown(container.dispose);

    const track = ExtensionTrackResult(
      id: '123',
      title: 'Test Track',
      artist: 'Test Artist',
      providerId: 'tidal-web',
    );

    final saved = await container
        .read(extensionControllerProvider.notifier)
        .downloadTrack(track, providerId: 'tidal-web');

    expect(saved, endsWith('/song.flac'));
    expect(verifiedExt, 'tidal-web');
    expect(channel.downloadCalls, 2);
  });

  test('downloadTrack does not retry when verification is cancelled', () async {
    SharedPreferences.setMockInitialValues({});
    final channel = _FakeVerificationChannel(
      downloadFailuresBeforeSuccess: 2,
      pending: const {'extensionId': 'tidal-web'},
    );
    addTearDown(channel.dispose);

    final container = ProviderContainer(
      overrides: [
        extensionChannelProvider.overrideWithValue(channel),
        extensionVerificationHandlerProvider.overrideWithValue(
          (_, _) async => false,
        ),
      ],
    );
    addTearDown(container.dispose);

    const track = ExtensionTrackResult(
      id: '456',
      title: 'Cancelled Track',
      artist: 'Test Artist',
      providerId: 'tidal-web',
    );

    await expectLater(
      container
          .read(extensionControllerProvider.notifier)
          .downloadTrack(track, providerId: 'tidal-web'),
      throwsA(isA<PlatformException>()),
    );
    expect(channel.downloadCalls, 1);
  });
}
