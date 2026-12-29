import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_log.dart';
import '../core/theme/mornye_text_theme.dart';
import '../core/theme/noc_palette.dart';
import '../core/widgets/noc_backdrop.dart';
import '../core/widgets/still_when_covered.dart';
import '../features/extensions/extension_controller.dart';
import '../features/extensions/extension_repo_screen.dart';
import '../features/home/home_screen.dart';
import '../features/library/collection_screen.dart';
import '../features/library/library_screen.dart';
import '../features/library/scan/scan_controller.dart';
import '../features/playback/mini_player.dart';
import '../features/search/search_screen.dart';
import '../features/settings/auto_backup_controller.dart';
import '../features/settings/settings_controller.dart';
import '../features/settings/settings_screen.dart';
import '../features/startup/startup_prompts.dart';
import '../features/startup/update_dialog.dart';
import '../features/startup/welcome_dialog.dart';
import '../features/startup/whats_new.dart';
import '../features/startup/whats_new_dialog.dart';
import '../third_party/mornye/page_sheet.dart';
import '../third_party/spotiflac/lazy_tab_view.dart';
import '../third_party/spotiflac/mornye_bottom_bar.dart';
import '../third_party/spotiflac/mornye_chrome.dart';
import '../third_party/spotiflac/runtime_profile_provider.dart';
import 'providers.dart';

/// The destinations, in the bar's order. Search is last, which also makes it
/// the button the folded bar keeps on its right.
enum _Tab { home, library, repo, search }

/// Window width from which a navigation rail replaces the bottom bar. As in
/// the navigation's source, tablets keep the bottom bar in both orientations;
/// the rail is for desktop-width windows.
const _navigationRailBreakpoint = 1440.0;

/// The app frame: Home, Library, the extension Repo and Search behind the
/// floating glass bar, with the mini-player riding on top of it. Settings
/// rises over it as a sheet, from the profile picture on Home.
///
/// The bar itself, its theme and its fold-on-scroll controller are the
/// navigation shell from `third_party/spotiflac`; this class wires them to
/// NocTune's screens the way that project's main shell does.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  // Extensions run on Android only, and their tab can be put away.
  var _tabs = _Tab.values;
  late _Tab _current = switch (ref.read(settingsProvider).startupTab) {
    StartupTab.home => _Tab.home,
    StartupTab.library => _Tab.library,
    StartupTab.search => _Tab.search,
  };
  final _homeNavigator = GlobalKey<NavigatorState>();
  final _libraryNavigator = GlobalKey<NavigatorState>();
  final _repoNavigator = GlobalKey<NavigatorState>();
  final _searchNavigator = GlobalKey<NavigatorState>();
  final _search = GlobalKey<SearchScreenState>();
  // Covers grow from a row into the page it opens within each of the three.
  final _homeHeroes = HeroController();
  final _libraryHeroes = HeroController();
  final _searchHeroes = HeroController();
  final _mornyeChrome = MornyeChromeController();
  DateTime? _lastBackPress;

  late final _startupPrompts = StartupPrompts(
    welcome: WelcomeStore(ref.read(sharedPreferencesProvider)),
    whatsNew: WhatsNewStore(ref.read(sharedPreferencesProvider)),
    installedVersion: () => ref.read(installedVersionProvider.future),
    showWhatsNew: (version) async {
      // A build with no notes written has nothing to say.
      if (mounted && kWhatsNew.isNotEmpty) {
        await showWhatsNewDialog(context, version);
      }
    },
    checkForUpdate: () async => ref.read(settingsProvider).checkForUpdates
        ? (await ref.read(updateServiceProvider.future)).check()
        : null,
    showWelcome: () => showWelcomeDialog(context),
    showUpdate: (prompt) async =>
        mounted ? showUpdateDialog(context, prompt) : null,
    canInterrupt: () => mounted && (ModalRoute.of(context)?.isCurrent ?? false),
    onUpdateChoice: (prompt, choice) async => applyUpdateChoice(
      await ref.read(updateServiceProvider.future),
      prompt,
      choice,
    ),
  );

  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => ref.read(autoBackupProvider.notifier).check(),
    );
    // Everything here waits for the first frame, so the home screen is on
    // screen before any of it starts.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Pick up files added or removed since the last launch.
      ref.read(scanControllerProvider.notifier).refreshIfPermitted();
      ref.read(extensionControllerProvider);
      _startupPrompts.run();
      ref.read(autoBackupProvider.notifier).check();
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _mornyeChrome.dispose();
    _homeHeroes.dispose();
    _libraryHeroes.dispose();
    _searchHeroes.dispose();
    super.dispose();
  }

  void _onNavTap(_Tab tab) {
    // Any tap on the bar brings the tabs back.
    _mornyeChrome.expand();
    if (_current == tab) {
      // A second tap on Search puts the keyboard up.
      if (tab == _Tab.search) {
        _searchNavigator.currentState?.popUntil((page) => page.isFirst);
        _search.currentState?.focusField();
      }
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _current = tab);
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _openSettings() {
    FocusManager.instance.primaryFocus?.unfocus();
    showMornyePageSheet<void>(
      context: context,
      builder: (_) => const SettingsScreen(),
    );
  }

  /// Opens the album or artist asked for from the player: in Home or Search
  /// if one of them is showing, in the library otherwise.
  void _openGroup(GroupRequest request) {
    if (_current == _Tab.repo) _onNavTap(_Tab.library);
    final pages = switch (_current) {
      _Tab.home => _homeNavigator,
      _Tab.search => _searchNavigator,
      _ => _libraryNavigator,
    };
    // The library may be opening for the first time.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      pages.currentState?.push(
        MaterialPageRoute<void>(
          builder: (_) => GroupScreen(
            group: request.group,
            name: request.name,
            artPath: request.artPath,
          ),
        ),
      );
    });
  }

  /// System back: leave an opened page of the tab, or the library's search,
  /// leave a search, return to Home, then ask for a second press before
  /// leaving.
  Future<void> _handleBackPress() async {
    final pages = switch (_current) {
      _Tab.home => _homeNavigator,
      _Tab.library => _libraryNavigator,
      _Tab.repo => _repoNavigator,
      _Tab.search => _searchNavigator,
    }.currentState;
    if (pages != null && await pages.maybePop()) {
      _lastBackPress = null;
      return;
    }
    if (!mounted) return;
    if (_current != _Tab.home) {
      _onNavTap(_Tab.home);
      _lastBackPress = null;
      return;
    }
    final now = DateTime.now();
    final last = _lastBackPress;
    if (last != null && now.difference(last) < const Duration(seconds: 2)) {
      await SystemNavigator.pop();
      return;
    }
    _lastBackPress = now;
    _showMessage('Press back again to exit', seconds: 2);
  }

  void _showMessage(String message, {int seconds = 4}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: Duration(seconds: seconds),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(playbackErrorProvider, (_, next) {
      final message = next.value;
      if (message == null) return;
      AppLog.instance.error('Playback', message);
      _showMessage(message);
    });
    ref.listen(openGroupProvider, (_, request) {
      if (request != null) _openGroup(request);
    });
    ref.listen(searchRequestProvider, (_, query) {
      if (query == null) return;
      if (_current != _Tab.search) _onNavTap(_Tab.search);
      _searchNavigator.currentState?.popUntil((page) => page.isFirst);
      // Search may be opening for the first time.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _search.currentState?.lookFor(query),
      );
    });
    ref.listen(scanControllerProvider, (previous, next) {
      final summary = next is ScanIdle ? next.lastScan : null;
      if (previous is! ScanRunning || summary == null) return;
      if (summary.cancelled) {
        _showMessage('Scan cancelled. ${summary.scanned} tracks were read.');
      } else if (summary.scanned > 0 || summary.removed > 0) {
        _showMessage(
          'Library updated: ${summary.scanned} added or changed, '
          '${summary.removed} removed.',
        );
      } else if (summary.total == 0) {
        _showMessage('No music was found on this device.');
      }
    });

    final repo =
        defaultTargetPlatform == TargetPlatform.android &&
        ref.watch(settingsProvider.select((s) => s.showRepoTab));
    _tabs = [
      for (final tab in _Tab.values)
        if (repo || tab != _Tab.repo) tab,
    ];
    if (!_tabs.contains(_current)) _current = _Tab.home;

    final palette = context.noc;
    final dark = Theme.of(context).brightness == Brightness.dark;
    // The bar keeps its own theme and is drawn as in its source app, except
    // for the colour of the active tab, which is NocTune's accent and so
    // follows the cover art.
    final barTheme = mornyeGlassTheme(
      Theme.of(context),
      glassClarity: ref.watch(
        settingsProvider.select((s) => s.navigationGlassClarity),
      ),
    );
    final extensionUpdates = ref.watch(
      extensionControllerProvider.select(
        (state) => state.extensions.where((e) => e.hasUpdate).length,
      ),
    );
    final destinations = [
      for (final tab in _tabs)
        switch (tab) {
          _Tab.home => const NavigationDestination(
            icon: Icon(CupertinoIcons.house_fill),
            label: 'Home',
          ),
          _Tab.library => const NavigationDestination(
            icon: Icon(CupertinoIcons.square_stack_fill),
            label: 'Library',
          ),
          _Tab.repo => NavigationDestination(
            icon: MornyeNavigationIcon(
              icon: CupertinoIcons.square_grid_2x2,
              badgeCount: extensionUpdates,
            ),
            label: 'Repo',
          ),
          _Tab.search => const NavigationDestination(
            icon: Icon(CupertinoIcons.search),
            label: 'Search',
          ),
        },
    ];
    final selectedIndex = _tabs.indexOf(_current);

    final screenSize = MediaQuery.sizeOf(context);
    final useNavigationRail = screenSize.width >= _navigationRailBreakpoint;
    // Folding the tabs is for touch layouts with room to spare: not while
    // typing, and not when the text is so large the folded bar would crowd.
    final canMinimizeChrome =
        ref.watch(settingsProvider.select((s) => s.foldNavigationOnScroll)) &&
        !useNavigationRail &&
        MediaQuery.viewInsetsOf(context).bottom == 0 &&
        MediaQuery.textScalerOf(context).scale(15) <= 20;

    Widget observeScroll(Widget child, int index) =>
        NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (canMinimizeChrome && index == selectedIndex) {
              return _mornyeChrome.handleScroll(notification);
            }
            return false;
          },
          child: child,
        );

    // Each tab has its own navigator, so opening an album or playlist keeps
    // the navigation and mini-player on screen.
    Widget page(_Tab tab) => switch (tab) {
      _Tab.home => Navigator(
        key: _homeNavigator,
        observers: [_homeHeroes],
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => HomeScreen(
            onOpenSettings: _openSettings,
            onOpenLibrary: () => _onNavTap(_Tab.library),
          ),
        ),
      ),
      _Tab.library => Navigator(
        key: _libraryNavigator,
        observers: [_libraryHeroes],
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => LibraryScreen(onOpenSettings: _openSettings),
        ),
      ),
      _Tab.repo => Navigator(
        key: _repoNavigator,
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => const ExtensionRepoScreen(),
        ),
      ),
      _Tab.search => Navigator(
        key: _searchNavigator,
        observers: [_searchHeroes],
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) =>
              SearchScreen(key: _search, onOpenSettings: _openSettings),
        ),
      ),
    };
    // Each destination is built the first time it is opened and then kept,
    // with its scroll position; hidden ones have their animations paused.
    //
    // Nothing is preloaded. The tab view can prepare a tab while the app is
    // idle, but it does that with a scheduler task that is retried without
    // pause for as long as any animation runs, and Home has one whenever
    // music plays.
    final pageView = LazyTabView(
      index: selectedIndex,
      children: [
        for (final (index, tab) in _tabs.indexed)
          KeyedSubtree(
            key: ValueKey('tab-${tab.name}'),
            child: observeScroll(page(tab), index),
          ),
      ],
    );

    final scaffold = Scaffold(
      // Content scrolls underneath the floating glass chrome.
      extendBody: true,
      body: NocBackdrop(
        child: useNavigationRail
            ? Row(
                children: [
                  SafeArea(
                    right: false,
                    bottom: false,
                    // On short windows the rail scrolls instead of
                    // overflowing.
                    child: LayoutBuilder(
                      builder: (context, constraints) => SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: constraints.maxHeight,
                          ),
                          child: IntrinsicHeight(
                            child: NavigationRail(
                              selectedIndex: selectedIndex,
                              onDestinationSelected: (index) =>
                                  _onNavTap(_tabs[index]),
                              labelType: NavigationRailLabelType.all,
                              backgroundColor: Colors.transparent,
                              destinations: [
                                for (final destination in destinations)
                                  NavigationRailDestination(
                                    icon: destination.icon,
                                    label: Text(destination.label),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  VerticalDivider(width: 1, color: palette.glassBorder),
                  Expanded(child: pageView),
                ],
              )
            : pageView,
      ),
      bottomNavigationBar: Theme(
        data: barTheme,
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: useNavigationRail
              ? const MiniPlayer()
              : ValueListenableBuilder<bool>(
                  valueListenable: _mornyeChrome,
                  builder: (context, collapsed, _) => MornyeBottomBar(
                    collapsed: canMinimizeChrome && collapsed,
                    destinations: destinations,
                    selectedIndex: selectedIndex,
                    onSelected: (index) => _onNavTap(_tabs[index]),
                    onHome: () => _onNavTap(_Tab.home),
                    onSearch: () => _onNavTap(_Tab.search),
                    blurEnabled: ref.watch(mornyeBlurEnabledProvider),
                  ),
                ),
        ),
      ),
    );

    // Back is handled here rather than popping the app's only route.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBackPress();
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        // Status and navigation bar icons that can be read on the page: dark
        // ones in the light theme. The dark hero and the player ask for
        // light ones where they are on screen.
        value: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
          statusBarBrightness: dark ? Brightness.dark : Brightness.light,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: dark
              ? Brightness.light
              : Brightness.dark,
          systemNavigationBarContrastEnforced: false,
        ),
        // The pages, the bar and the mini-player hold still under the
        // notification shade.
        child: StillWhenCovered(child: scaffold),
      ),
    );
  }
}
