import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/features/startup/startup_prompts.dart';
import 'package:noctune/features/startup/update_dialog.dart';
import 'package:noctune/features/startup/update_service.dart';
import 'package:noctune/features/startup/first_run_page.dart';
import 'package:noctune/third_party/mornye/onboarding/onboarding_step.dart';
import 'package:noctune/features/startup/whats_new_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

UpdatePrompt _prompt({bool required = false}) => UpdatePrompt(
  release: ReleaseInfo(
    version: const AppVersion(1, 2, 0),
    url: Uri.parse('https://example.com/release'),
  ),
  installed: const AppVersion(1, 0, 0),
  required: required,
);

const _installed = AppVersion(1, 1, 0, 20);

void main() {
  late SharedPreferences prefs;
  late List<String> events;
  late bool mainScreenInFront;
  UpdatePrompt? available;

  /// [lastVersion] is the version the previous launch ran. Left out with
  /// [welcomeSeen], it is this one: an ordinary restart.
  Future<void> start({
    bool welcomeSeen = false,
    String? lastVersion,
    bool versionRecorded = true,
  }) async {
    SharedPreferences.setMockInitialValues({
      if (welcomeSeen) 'welcome_seen': true,
      if (welcomeSeen && versionRecorded)
        'last_version_run': lastVersion ?? '$_installed',
    });
    prefs = await SharedPreferences.getInstance();
    events = [];
    mainScreenInFront = true;
    available = null;
  }

  StartupPrompts prompts() => StartupPrompts(
    welcome: WelcomeStore(prefs),
    whatsNew: WhatsNewStore(prefs),
    installedVersion: () async => _installed,
    showWhatsNew: (version) async => events.add('whats new $version'),
    checkForUpdate: () async {
      events.add('check');
      return available;
    },
    showUpdate: (prompt) async {
      events.add('update shown');
      return UpdateChoice.later;
    },
    canInterrupt: () => mainScreenInFront,
    onUpdateChoice: (prompt, choice) async => events.add('chose $choice'),
  );

  test('opening the app ends the first run', () async {
    await start();

    await prompts().run();

    expect(events, ['check']);
    expect(WelcomeStore(prefs).isPending, isFalse);
  });

  test('an interrupted first run goes on where it was', () async {
    await start();
    final store = WelcomeStore(prefs);
    expect(store.page, isNull);
    store
      ..page = OnboardingPage.folder
      ..restored = true;
    expect(WelcomeStore(prefs).page, OnboardingPage.folder);
    expect(WelcomeStore(prefs).restored, isTrue);

    await store.markSeen();
    expect(store.page, isNull);
    expect(store.restored, isFalse);
  });

  test('no update popup when the app is up to date', () async {
    await start(welcomeSeen: true);

    await prompts().run();

    expect(events, isNot(contains('update shown')));
  });

  test('an optional update does not cover something in front', () async {
    await start(welcomeSeen: true);
    available = _prompt();
    mainScreenInFront = false;

    await prompts().run();

    expect(events, ['check']);
  });

  test('a required update is shown even then', () async {
    await start(welcomeSeen: true);
    available = _prompt(required: true);
    mainScreenInFront = false;

    await prompts().run();

    expect(events, contains('update shown'));
  });

  test('running again, as on resume, shows nothing twice', () async {
    await start(welcomeSeen: true);
    available = _prompt();
    final startup = prompts();

    await Future.wait([startup.run(), startup.run()]);
    await startup.run();

    expect(events.where((event) => event == 'update shown'), hasLength(1));
  });

  test('the first launch after an update says what is new, once', () async {
    await start(welcomeSeen: true, lastVersion: '1.0.0+19');

    await prompts().run();
    expect(events, ['whats new 1.1.0+20', 'check']);

    events.clear();
    await prompts().run();
    expect(events, ['check']);
  });

  test('updating from a version that kept no record counts too', () async {
    await start(welcomeSeen: true, versionRecorded: false);

    await prompts().run();

    expect(events, contains('whats new 1.1.0+20'));
  });

  test('a new installation is not told what is new', () async {
    await start();

    await prompts().run();
    await prompts().run();

    expect(events.where((event) => event.startsWith('whats new')), isEmpty);
  });

  test('what is new waits for a launch with the main screen in front', () async {
    await start(welcomeSeen: true, lastVersion: '1.0.0+19');
    mainScreenInFront = false;

    await prompts().run();
    expect(events, ['check']);

    mainScreenInFront = true;
    await prompts().run();
    await prompts().run();
    expect(events.where((event) => event.startsWith('whats new')), [
      'whats new 1.1.0+20',
    ]);
  });
}
