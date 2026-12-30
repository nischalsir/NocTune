import 'dart:convert';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/core/widgets/pill_button.dart';
import 'package:noctune/features/extensions/extension_channel.dart';
import 'package:noctune/features/extensions/extension_controller.dart';
import 'package:noctune/features/extensions/extension_detail_page.dart';
import 'package:noctune/features/extensions/extension_downloads_screen.dart';
import 'package:noctune/features/extensions/extension_health.dart';
import 'package:noctune/features/extensions/extension_models.dart';
import 'package:noctune/features/extensions/extension_priority_page.dart';
import 'package:noctune/features/extensions/extension_repo_screen.dart';
import 'package:noctune/features/extensions/extension_repositories.dart';
import 'package:noctune/features/extensions/extension_repositories_page.dart';
import 'package:noctune/features/extensions/extensions_screen.dart';
import 'package:noctune/features/search/search_screen.dart';
import 'package:noctune/third_party/mornye/service_health.dart';
import 'package:noctune/third_party/mornye/switch.dart';

import '../settings/harness.dart';

/// Keeps extensions the way the phone does: each change is saved and the
/// whole list comes back.
class _Channel extends ExtensionChannel {
  _Channel(this.maps);

  final List<Map<Object?, Object?>> maps;
  final saved = <String, Map<String, Object?>>{};
  final latest = <String, String>{};
  final installs = <String>[];

  /// Thrown by whatever is asked next.
  PlatformException? fails;

  List<InstalledExtension> get _list {
    if (fails case final failure?) {
      fails = null;
      throw failure;
    }
    return [
      for (final map in maps)
        InstalledExtension.fromMap({
          ...map,
          'latestVersion': latest[map['id']] ?? '',
          'settings': [
            for (final field in (map['settings'] as List?) ?? const [])
              {
                ...field as Map,
                'value': saved[map['id']]?[field['key']] ?? field['default'],
              },
          ],
        }),
    ];
  }

  Map<Object?, Object?> _of(String id) =>
      maps.firstWhere((map) => map['id'] == id);

  @override
  bool get isSupported => true;

  @override
  Future<List<InstalledExtension>> init({required String musicDir}) async =>
      _list;

  @override
  Future<List<InstalledExtension>> list() async => _list;

  @override
  Future<List<InstalledExtension>> checkUpdates() async => _list;

  @override
  Future<List<InstalledExtension>> setEnabled(String id, bool enabled) async {
    final list = _list;
    _of(id)['enabled'] = enabled;
    return list.isEmpty ? list : _list;
  }

  @override
  Future<List<InstalledExtension>> remove(String id) async {
    maps.removeWhere((map) => map['id'] == id);
    return _list;
  }

  @override
  Future<List<InstalledExtension>> installFromUrl(String url) async {
    installs.add(url);
    return _list;
  }

  @override
  Future<List<InstalledExtension>> updateFromRegistry({String? id}) async {
    final list = _list;
    if (id == null) return list;
    if (!maps.any((map) => map['id'] == id)) {
      maps.add({'id': id, 'displayName': id, 'version': '9.0.0'});
    }
    if (latest.remove(id) case final version?) _of(id)['version'] = version;
    return _list;
  }

  /// What the runtime was told the user's repositories offer.
  List<Map<String, String>> offered = const [];

  @override
  Future<List<InstalledExtension>> setRepositoryExtensions(
    List<Map<String, String>> extensions,
  ) async {
    offered = extensions;
    return _list;
  }

  @override
  Future<Map<String, Object?>> getSettings(String id) async =>
      saved[id] ?? const {};

  @override
  Future<List<InstalledExtension>> updateSettings(
    String id,
    Map<String, Object?> settings,
  ) async {
    final list = _list;
    final kept = saved.putIfAbsent(id, () => {});
    for (final MapEntry(:key, :value) in settings.entries) {
      value == null ? kept.remove(key) : kept[key] = value;
    }
    return list.isEmpty ? list : _list;
  }

  @override
  Future<List<InstalledExtension>> setPriority(List<String> ids) async {
    final list = _list;
    maps.sort(
      (a, b) => ids.indexOf('${a['id']}').compareTo(ids.indexOf('${b['id']}')),
    );
    return list.isEmpty ? list : _list;
  }
}

_Channel _some() => _Channel([
  {
    'id': 'alpha',
    'displayName': 'Alpha',
    'version': '1.0.0',
    'description': 'Finds songs.',
    'hasMetadataProvider': true,
    'hasCustomSearch': true,
    'searchPlaceholder': 'Search Alpha',
    'hasDownloadProvider': true,
    'qualityOptions': [
      {'id': 'best', 'label': 'Best'},
      {'id': 'small', 'label': 'Small', 'description': 'Smaller files'},
    ],
    'settings': [
      {'key': 'safe', 'type': 'boolean', 'label': 'Safe', 'default': false},
      {
        'key': 'region',
        'type': 'select',
        'label': 'Region',
        'default': 'US',
        'options': ['US', 'NP'],
      },
      {'key': 'limit', 'type': 'number', 'label': 'Limit', 'default': 20},
      {'key': 'token', 'type': 'string', 'label': 'Token', 'secret': true},
      {'key': 'test', 'type': 'button', 'label': 'Test', 'action': 'test'},
    ],
  },
  {
    'id': 'beta',
    'displayName': 'Beta',
    'version': '2.0.0',
    'description': 'Brings lyrics.',
    'hasLyricsProvider': true,
  },
  {
    'id': 'gamma',
    'displayName': 'Gamma',
    'version': '3.0.0',
    'status': 'error',
    'errorMessage': 'index.js is missing',
  },
]);

void main() {
  final app = SettingsHarness();

  final registries = <String, String>{};
  final health = <String, HealthAnswer>{};
  tearDown(() {
    registries.clear();
    health.clear();
  });

  Future<void> pump(WidgetTester tester, Widget page, _Channel channel) =>
      app.pump(
        tester,
        page,
        overrides: [
          extensionChannelProvider.overrideWithValue(channel),
          registryFetchProvider.overrideWithValue(
            (url) async => switch (registries['$url']) {
              final body? => utf8.encode(body),
              null => throw const RepositoryException(
                'There is no registry.json there',
              ),
            },
          ),
          healthFetchProvider.overrideWithValue(
            (check) async =>
                health[check.url] ?? (throw const FormatException()),
          ),
        ],
      );
  List<InstalledExtension> installed() =>
      app.container.read(extensionControllerProvider).extensions;

  group('Extensions', () {
    testWidgets('lists what is installed; one that failed says why and has '
        'no switch to turn', (tester) async {
      final channel = _some()..latest['beta'] = '2.1.0';
      await pump(tester, const ExtensionsScreen(), channel);
      await reveal(tester, find.text('Gamma'));
      expect(find.text('v1.0.0'), findsOneWidget);
      expect(find.text('v2.0.0 · Update available'), findsOneWidget);
      expect(find.text('index.js is missing'), findsOneWidget);
      final switches = tester
          .widgetList<MornyeSwitch>(find.byType(MornyeSwitch))
          .toList();
      expect(
        [for (final s in switches) s.onChanged != null],
        [true, true, false],
      );

      await reveal(tester, find.byType(MornyeSwitch).first);
      await tester.tap(find.byType(MornyeSwitch).first);
      await tester.pumpAndSettle();
      expect(channel.maps.first['enabled'], isFalse);
      expect(installed().first.enabled, isFalse);
    });

    testWidgets('a switch that could not be turned says so and stays', (
      tester,
    ) async {
      final channel = _some();
      await pump(tester, const ExtensionsScreen(), channel);
      await reveal(tester, find.text('Beta'));
      await reveal(tester, find.byType(MornyeSwitch).first);
      channel.fails = PlatformException(code: 'x', message: 'Disk full');
      await tester.tap(find.byType(MornyeSwitch).first);
      await tester.pumpAndSettle();
      expect(find.text("Couldn't change Alpha: Disk full"), findsOneWidget);
      expect(installed().first.enabled, isTrue);
    });

    testWidgets('an address is checked before it is used', (tester) async {
      final channel = _some();
      await pump(tester, const ExtensionsScreen(), channel);
      await tapText(tester, 'Install from an address');
      await tester.enterText(find.byType(TextField), 'example.com');
      await tester.tap(find.widgetWithText(PillButton, 'Install'));
      await tester.pumpAndSettle();
      expect(find.textContaining('starting with https://'), findsOneWidget);
      expect(channel.installs, isEmpty);

      await tester.enterText(
        find.byType(TextField),
        'https://example.com/a.sflx',
      );
      await tester.tap(find.widgetWithText(PillButton, 'Install'));
      await tester.pumpAndSettle();
      expect(channel.installs, ['https://example.com/a.sflx']);
      expect(find.text('Extension installed successfully'), findsOneWidget);
    });

    testWidgets('the search provider is the one the Search tab keeps', (
      tester,
    ) async {
      await pump(tester, const ExtensionsScreen(), _some());
      expect(find.text('Auto (Alpha)'), findsOneWidget);
      await tapText(tester, 'Search Provider');
      await tapText(tester, 'Library only');
      expect(
        app.preferences.getString(kSelectedSearchProviderPrefKey),
        kSearchLibraryOnly,
      );
      await tapText(tester, 'Search Provider');
      await tapText(tester, 'Auto');
      expect(app.preferences.getString(kSelectedSearchProviderPrefKey), null);
      expect(find.text('Auto (Alpha)'), findsOneWidget);
    });

    testWidgets('with none installed it says how to get one', (tester) async {
      await pump(tester, const ExtensionsScreen(), _Channel([]));
      expect(find.text('No extensions installed'), findsOneWidget);
      expect(find.text('Needs two extensions or more'), findsOneWidget);
    });
  });

  group('an extension', () {
    const page = ExtensionDetailPage(extensionId: 'alpha');

    testWidgets('keeps each of its settings as it is changed', (tester) async {
      final channel = _some();
      await pump(tester, page, channel);
      await reveal(tester, switchOf('Safe'));
      await tester.tap(switchOf('Safe'));
      await tester.pumpAndSettle();
      await tapText(tester, 'Region');
      await tapText(tester, 'NP');
      expect(channel.saved['alpha'], {'safe': true, 'region': 'NP'});
      expect(find.text('NP'), findsOneWidget);

      await tapText(tester, 'Limit');
      await tester.enterText(find.byType(TextField), 'many');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid number.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '2,5');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(channel.saved['alpha']!['limit'], 2.5);

      // Empty is the default again.
      await tapText(tester, 'Limit');
      await tester.enterText(find.byType(TextField), '');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(channel.saved['alpha']!.containsKey('limit'), isFalse);
      expect(find.text('20'), findsOneWidget);

      await tapText(tester, 'Token');
      await tester.enterText(find.byType(TextField), 'hidden words');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(channel.saved['alpha']!['token'], 'hidden words');
      expect(find.text('hidden words'), findsNothing);
      expect(find.text('••••••••'), findsOneWidget);
      expect(find.text("NocTune can't run this action."), findsOneWidget);
    });

    testWidgets('shows the quality that was chosen, and keeps a new one', (
      tester,
    ) async {
      final channel = _some()..saved['alpha'] = {'quality': 'small'};
      await pump(tester, page, channel);
      await reveal(tester, find.text('Small'));
      Finder ticked(String label) => find.bySemanticsLabel(RegExp('^$label'));
      expect(
        tester.getSemantics(ticked('Small')),
        isSemantics(isSelected: true),
      );
      await tapText(tester, 'Best');
      expect(channel.saved['alpha']!['quality'], 'best');
      expect(
        tester.getSemantics(ticked('Best')),
        isSemantics(isSelected: true),
      );
    });

    testWidgets('a setting that was not saved says so', (tester) async {
      final channel = _some();
      await pump(tester, page, channel);
      await reveal(tester, switchOf('Safe'));
      channel.fails = PlatformException(code: 'x', message: 'Disk full');
      await tester.tap(switchOf('Safe'));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't save Safe: Disk full"), findsOneWidget);
      expect(tester.widget<MornyeSwitch>(switchOf('Safe')).value, isFalse);
    });

    testWidgets('updates, and says when it could not', (tester) async {
      final channel = _some()..latest['alpha'] = '1.5.0';
      await pump(tester, page, channel);
      await tapText(tester, 'Update to v1.5.0');
      expect(find.text('Alpha updated to v1.5.0'), findsOneWidget);
      await tapText(tester, 'Check for an update');
      expect(find.text('No newer version of Alpha was found'), findsOneWidget);
    });

    testWidgets('is removed only once that is agreed to', (tester) async {
      final channel = _some();
      await pump(tester, const ExtensionsScreen(), channel);
      await tapText(tester, 'Alpha');
      await tapText(tester, 'Remove Extension');
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(installed(), hasLength(3));
      await tapText(tester, 'Remove Extension');
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(installed().map((e) => e.id), ['beta', 'gamma']);
      expect(find.byType(ExtensionDetailPage), findsNothing);
    });
  });

  group('Extension Repo', () {
    testWidgets('finds extensions by word and by what they do', (tester) async {
      await pump(tester, const ExtensionRepoScreen(), _some());
      expect(
        find.text('${3 + kPreinstalledMornyeExtensions.length} extensions'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), 'brings lyr');
      await tester.pumpAndSettle();
      expect(find.text('1 extension'), findsOneWidget);
      expect(find.text('Beta'), findsOneWidget);
      await tester.tap(find.text('Download'));
      await tester.pumpAndSettle();
      expect(find.text('No extensions found'), findsOneWidget);
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);
    });

    testWidgets('installs a built-in one that was removed', (tester) async {
      final channel = _some();
      await pump(tester, const ExtensionRepoScreen(), channel);
      await tester.enterText(find.byType(TextField), 'jellyfin');
      await tester.pumpAndSettle();
      channel.fails = PlatformException(code: 'x', message: 'No connection');
      await tester.tap(find.text('Install'));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't get Jellyfin: No connection"), findsOneWidget);
      expect(find.text('Install'), findsOneWidget);
      await tester.tap(find.text('Install'));
      await tester.pumpAndSettle();
      expect(installed().last.id, 'jellyfin');
      expect(find.text('Installed'), findsOneWidget);
    });
  });

  group('Provider Priority', () {
    testWidgets('is saved with Save, and leaving without asks first', (
      tester,
    ) async {
      final channel = _some();
      await pump(tester, const ExtensionsScreen(), channel);
      await tapText(tester, 'Set the order extensions are asked in');
      expect(find.byTooltip('Save'), findsNothing);

      Future<void> dragFirstDown() async {
        final handle = find.byIcon(CupertinoIcons.line_horizontal_3).first;
        final finger = await tester.startGesture(tester.getCenter(handle));
        await tester.pump(const Duration(milliseconds: 100));
        for (var i = 0; i < 8; i++) {
          await finger.moveBy(const Offset(0, 11));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await finger.up();
        await tester.pumpAndSettle();
      }

      await dragFirstDown();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Discard Changes?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(ExtensionPriorityPage), findsOneWidget);

      await tester.tap(find.byTooltip('Save'));
      await tester.pumpAndSettle();
      expect(installed().map((e) => e.id), ['beta', 'alpha', 'gamma']);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ExtensionPriorityPage), findsNothing);
    });
  });

  group('Repositories', () {
    const address =
        'https://raw.githubusercontent.com/user/repo/HEAD/registry.json';
    final registry = jsonEncode({
      'name': 'Friends',
      'extensions': [
        {
          'id': 'delta',
          'display_name': 'Delta',
          'version': '1.2.0',
          'description': 'Brings more lyrics.',
          'category': 'lyrics',
          'download_url': 'https://example.com/delta.ext',
          'sha256': 'a' * 64,
        },
        {'id': 'plain', 'download_url': 'http://example.com/plain.ext'},
      ],
    });

    Future<void> add(WidgetTester tester, String link) async {
      await tester.tap(find.text('Add repository'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), link);
      await tester.tap(find.widgetWithText(PillButton, 'Add'));
      await tester.pumpAndSettle();
    }

    testWidgets('one is added from its GitHub link, kept, and removed', (
      tester,
    ) async {
      registries[address] = registry;
      final channel = _some();
      await pump(tester, const ExtensionRepositoriesPage(), channel);

      await add(tester, 'https://github.com/user/repo');
      expect(find.text('Friends'), findsOneWidget);
      expect(find.text('1 extension'), findsOneWidget);
      expect(app.preferences.getStringList(ExtensionRepositories.key), [
        address,
      ]);
      expect(channel.offered.single, {
        'id': 'delta',
        'version': '1.2.0',
        'downloadUrl': 'https://example.com/delta.ext',
        'sha256': 'a' * 64,
      });

      await tester.tap(find.byTooltip('Remove Friends'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PillButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(find.text('Friends'), findsNothing);
      expect(channel.offered, isEmpty);
    });

    testWidgets('one that cannot be read says why and is not kept', (
      tester,
    ) async {
      registries['https://example.com/page'] = '<html>';
      await pump(tester, const ExtensionRepositoriesPage(), _some());

      await add(tester, 'https://example.com/page');
      expect(find.textContaining('This is a web page'), findsOneWidget);

      await tester.enterText(
        find.byType(TextField),
        'https://github.com/user/other',
      );
      await tester.tap(find.widgetWithText(PillButton, 'Add'));
      await tester.pumpAndSettle();
      expect(find.text('There is no registry.json there'), findsOneWidget);
      expect(app.preferences.getStringList(ExtensionRepositories.key), isNull);
    });

    testWidgets('its extensions are in the Repo and can be installed', (
      tester,
    ) async {
      registries[address] = registry;
      final channel = _some();
      await pump(tester, const ExtensionRepoScreen(), channel);
      await app.container
          .read(extensionRepositoriesProvider.notifier)
          .add('https://github.com/user/repo');
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'delta');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delta'));
      await tester.pumpAndSettle();
      expect(find.text('Friends'), findsOneWidget);
      await tester.tap(find.widgetWithText(PillButton, 'Install'));
      await tester.pumpAndSettle();
      expect(installed().map((e) => e.id), contains('delta'));
    });
  });

  group('Service status', () {
    _Channel watched() {
      final channel = _some();
      channel.maps.first.addAll({
        'permissions': ['network:status.example.com', 'storage'],
        'urlPatterns': ['music.example.com'],
        'serviceHealth': [
          {
            'id': 'api',
            'label': 'Search service',
            'url': 'https://status.example.com/health',
            'required': true,
          },
          {'id': 'other', 'label': 'Stray', 'url': 'https://elsewhere.com/'},
        ],
      });
      return channel;
    }

    testWidgets('is shown for each service, and asked again on demand', (
      tester,
    ) async {
      const url = 'https://status.example.com/health';
      health[url] = (code: 200, body: utf8.encode('{"status":"ok"}'));
      await pump(
        tester,
        const ExtensionDetailPage(extensionId: 'alpha'),
        watched(),
      );
      await reveal(tester, find.text('Search service'));
      expect(find.textContaining('Online · HTTP 200'), findsOneWidget);
      // An address the extension didn't declare is not asked.
      expect(
        find.textContaining('does not declare its address'),
        findsOneWidget,
      );
      expect(find.text('Degraded'), findsOneWidget);

      health[url] = (code: 500, body: const []);
      await reveal(tester, find.byTooltip('Check again'));
      await tester.tap(find.byTooltip('Check again'));
      await tester.pumpAndSettle();
      expect(find.text('Offline'), findsOneWidget);

      await reveal(tester, find.text('Network access to status.example.com'));
      await reveal(tester, find.text('Keeps its own data'));
    });

    testWidgets('is beside the version in the list', (tester) async {
      health['https://status.example.com/health'] = (code: 500, body: const []);
      await pump(tester, const ExtensionsScreen(), watched());
      expect(find.textContaining('v1.0.0 · Offline'), findsOneWidget);
    });
  });

  testWidgets('no extension page overflows with large text on a small phone', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final page in const [
      ExtensionRepoScreen(),
      ExtensionDetailPage(extensionId: 'alpha'),
      ExtensionDetailPage(extensionId: 'gamma'),
      ExtensionDetailPage(extensionId: 'deezer'),
      ExtensionPriorityPage(),
      ExtensionDownloadsScreen(),
      ExtensionRepositoriesPage(),
    ]) {
      await pump(tester, page, _some());
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$page');
    }
  });

  group('the Material look', () {
    final material = SettingsHarness(kept: const {'theme_style': 'material'});
    late _Channel channel;

    Future<void> pump(WidgetTester tester, Widget page) async {
      await material.pump(
        tester,
        page,
        overrides: [
          extensionChannelProvider.overrideWithValue(channel),
          registryFetchProvider.overrideWithValue(
            (url) async => switch (registries['$url']) {
              final body? => utf8.encode(body),
              null => throw const RepositoryException(
                'There is no registry.json there',
              ),
            },
          ),
          healthFetchProvider.overrideWithValue(
            (check) async =>
                health[check.url] ?? (throw const FormatException()),
          ),
        ],
        settle: false,
      );
      await settle(tester);
    }

    setUp(() => channel = _some());

    testWidgets('lists what is on the phone, then what there is to add', (
      tester,
    ) async {
      await pump(tester, const ExtensionRepoScreen());
      expect(find.text('Extensions'), findsWidgets);
      expect(find.text('On this phone'), findsOneWidget);
      expect(find.text('Could not start'), findsOneWidget);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
      await settle(tester);
      expect(find.text('To add'), findsOneWidget);
    });

    testWidgets('a tab keeps what brings that', (tester) async {
      await pump(tester, const ExtensionRepoScreen());
      await tester.tap(find.text('Lyrics').first);
      await settle(tester);
      expect(find.text('Beta'), findsOneWidget);
      expect(find.text('Alpha'), findsNothing);
      await tester.tap(find.text('All'));
      await settle(tester);
      expect(find.text('Alpha'), findsOneWidget);
    });

    testWidgets('search finds by word, and Back closes it first', (
      tester,
    ) async {
      await pump(tester, const ExtensionRepoScreen());
      await tester.tap(find.byTooltip('Search extensions...'));
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'jelly');
      await settle(tester);
      expect(find.text('Jellyfin'), findsOneWidget);
      expect(find.text('Alpha'), findsNothing);
      await tester.enterText(find.byType(TextField), 'zzz');
      await settle(tester);
      expect(find.text('No extensions found'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Alpha'), findsOneWidget);
    });

    testWidgets('installs one, and says when that failed', (tester) async {
      await pump(tester, const ExtensionRepoScreen());
      await tester.tap(find.byTooltip('Search extensions...'));
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'jelly');
      await settle(tester);
      channel.fails = PlatformException(code: 'x', message: 'No connection');
      await tester.tap(find.byTooltip('Install'));
      await settle(tester);
      expect(find.text("Couldn't get Jellyfin: No connection"), findsOneWidget);
      await tester.tap(find.byTooltip('Install'));
      await settle(tester);
      expect(channel.maps.last['id'], 'jellyfin');
      expect(find.byTooltip('Install'), findsNothing);
    });

    testWidgets('updates one from its row', (tester) async {
      channel.latest['beta'] = '2.1.0';
      await pump(tester, const ExtensionRepoScreen());
      expect(find.text('Version 2.1.0 is ready'), findsOneWidget);
      expect(find.text('1 update is ready'), findsOneWidget);
      await tester.tap(find.text('Update').last);
      await settle(tester);
      expect(channel._of('beta')['version'], '2.1.0');
      expect(find.text('Version 2.1.0 is ready'), findsNothing);
    });

    testWidgets('a row opens its page, which switches and removes it', (
      tester,
    ) async {
      await pump(tester, const ExtensionRepoScreen());
      await tester.tap(find.text('Beta'));
      await settle(tester);
      expect(find.text('Version 2.0.0'), findsOneWidget);
      expect(find.text('Brings lyrics.'), findsOneWidget);
      await tester.tap(find.byType(Switch));
      await settle(tester);
      expect(channel._of('beta')['enabled'], isFalse);
      await tester.tap(find.byTooltip('Remove'));
      await settle(tester);
      await tester.tap(find.widgetWithText(PillButton, 'Remove'));
      await settle(tester);
      expect(channel.maps.map((map) => map['id']), isNot(contains('beta')));
      expect(find.text('Version 2.0.0'), findsNothing);
      expect(find.text('Alpha'), findsOneWidget);
    });

    testWidgets('a page keeps the settings and the quality', (tester) async {
      await pump(tester, const ExtensionDetailPage(extensionId: 'alpha'));
      await tester.scrollUntilVisible(
        find.text('Safe'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await settle(tester);
      await tester.tap(find.byType(Switch).last);
      await settle(tester);
      expect(channel.saved['alpha'], containsPair('safe', true));
    });

    testWidgets('a repository is added and removed in the sheet', (
      tester,
    ) async {
      registries['https://raw.githubusercontent.com/user/repo/HEAD/registry.json'] =
          jsonEncode({
            'name': 'Friends',
            'extensions': [
              {
                'id': 'delta',
                'display_name': 'Delta',
                'version': '1.2.0',
                'tags': ['playlists'],
                'download_url': 'https://example.com/delta.ext',
                'sha256': 'a' * 64,
              },
            ],
          });
      await pump(tester, const ExtensionRepoScreen());
      Future<void> open() async {
        await tester.tap(find.byTooltip('Repositories'));
        await settle(tester);
      }

      await open();
      expect(find.text('Built-in repository'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'https://example.com/no');
      await tester.tap(find.text('Add'));
      await settle(tester);
      expect(find.text('There is no registry.json there'), findsOneWidget);
      await tester.enterText(
        find.byType(TextField),
        'https://github.com/user/repo',
      );
      await tester.tap(find.text('Add'));
      await settle(tester);
      expect(find.text('Built-in repository'), findsNothing);
      // What only its repository's tags tell gets a tab too.
      expect(find.text('Playlists'), findsOneWidget);

      await open();
      expect(find.text('Friends'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove Friends'));
      await settle(tester);
      await tester.tap(find.widgetWithText(PillButton, 'Remove'));
      await settle(tester);
      expect(find.text('Friends'), findsNothing);
    });

    testWidgets('nothing overflows with large text on a small phone', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final page in const [
        ExtensionRepoScreen(),
        ExtensionDetailPage(extensionId: 'alpha'),
        ExtensionDetailPage(extensionId: 'gamma'),
        ExtensionDetailPage(extensionId: 'deezer'),
      ]) {
        channel = _some();
        await pump(tester, page);
        tester.view.physicalSize = const Size(320, 568);
        await settle(tester);
        await tester.drag(
          find.byType(Scrollable).first,
          const Offset(0, -3000),
        );
        await settle(tester);
        expect(tester.takeException(), isNull, reason: '$page');
      }
    });
  });
}

/// Past every animation but the picture's own, which never ends.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}
