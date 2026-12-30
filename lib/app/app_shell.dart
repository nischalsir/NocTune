import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_log.dart';
import '../core/theme/app_look.dart';
import '../core/theme/mornye_text_theme.dart';
import '../core/theme/noc_palette.dart';
import '../core/theme/theme_glide.dart';
import '../core/tr.dart';
import '../core/widgets/noc_backdrop.dart';
import '../core/widgets/page_in_front.dart';
import '../core/widgets/still_when_covered.dart';
import '../features/extensions/extension_auto_update.dart';
import '../features/extensions/extension_controller.dart';
import '../features/extensions/extension_downloads_screen.dart';
import '../features/extensions/extension_repo_screen.dart';
import '../features/home/home_screen.dart';
import '../features/library/collection_screen.dart';
import '../features/library/library_screen.dart';
import '../features/library/scan/scan_controller.dart';
import '../features/lock_player/lock_player_service.dart';
import '../features/lyrics/lock_screen_lyrics_feed.dart';
import '../features/notices/outside_notices.dart';
import '../features/playback/mini_player.dart';
import '../features/search/search_screen.dart';
import '../features/settings/auto_backup_controller.dart';
import '../features/settings/settings_controller.dart';
import '../features/settings/places/settings_places_root.dart';
import '../features/settings/settings_page_frame.dart';
import '../features/settings/settings_screen.dart';
import '../features/startup/startup_prompts.dart';
import '../features/startup/update_dialog.dart';
import '../third_party/mornye/apk_downloader.dart';
import '../features/startup/first_run_page.dart';
import '../features/startup/whats_new.dart';
import '../features/startup/whats_new_dialog.dart';
import '../third_party/mornye/material/material_layer.dart'
    show MaterialMotionScope, MaterialMotionTier;
import '../third_party/mornye/material/page_recede.dart';
import '../third_party/mornye/material/floating_chrome.dart';
import '../third_party/mornye/material/holiday_snow.dart';
import '../third_party/mornye/material/look_icon.dart';
import '../third_party/mornye/material/phone_page_transition.dart';
import '../third_party/mornye/material/steady_page_route.dart';
import '../third_party/mornye/material/tab_transition.dart';
import '../third_party/mornye/opening/opening_places.dart';
import '../third_party/mornye/opening/app_opening.dart';
import '../third_party/mornye/page_sheet.dart';
import '../third_party/mornye/track_artwork_folder.dart';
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
      // The file it was installed from has done its work.
      unawaited(ApkDownloader.clean());
      // A build with no notes written has nothing to say.
      if (mounted && kWhatsNew.isNotEmpty) {
        await showWhatsNewDialog(context, version);
      }
    },
    checkForUpdate: () async => ref.read(settingsProvider).checkForUpdates
        ? (await ref.read(updateServiceProvider.future)).check()
        : null,
    showUpdate: (prompt) async {
      if (!mounted) return null;
      ref
          .read(outsideNoticesProvider)
          .versionTold(prompt.release.version.label);
      return showUpdateDialog(context, prompt);
    },
    canInterrupt: () => mounted && (ModalRoute.of(context)?.isCurrent ?? false),
    onUpdateChoice: (prompt, choice) async => applyUpdateChoice(
      await ref.read(updateServiceProvider.future),
      prompt,
      choice,
    ),
  );

  late final AppLifecycleListener _lifecycle;

  /// Android's back swipe moves the Material look's pages with the finger:
  /// one over the whole app first, then the tab's.
  late final _backSwipe = PageBackSwipe(() {
    final root = Navigator.of(context, rootNavigator: true);
    return [
      if (root.canPop())
        root
      else
        switch (_current) {
          _Tab.home => _homeNavigator,
          _Tab.library => _libraryNavigator,
          _Tab.repo => _repoNavigator,
          _Tab.search => _searchNavigator,
        }.currentState,
    ];
  });
  Timer? _updateExtensions;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(_backSwipe);
    AppLog.instance.detailed = ref.read(settingsProvider).detailedLogging;
    _lifecycle = AppLifecycleListener(
      onResume: () {
        ref.read(autoBackupProvider.notifier).check();
        ref.read(extensionAutoUpdateProvider.notifier).check();
        unawaited(TrackArtworkFolder.instance.refresh(quietly: true));
        if (ref.read(materialLookProvider)?.wallpaper ?? false) {
          unawaited(ref.read(wallpaperColorsProvider.notifier).refresh());
        }
      },
    );
    // Everything here waits for the first frame, so the home screen is on
    // screen before any of it starts.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Pick up files added or removed since the last launch.
      ref.read(scanControllerProvider.notifier).refreshIfPermitted();
      ref.read(extensionControllerProvider);
      ref.read(outsideNoticesProvider).onOpened(_openNotice);
      ref.read(lockPlayerProvider);
      // Followed for as long as the app runs, whatever covers this page.
      ProviderScope.containerOf(context, listen: false)
        ..listen(lockScreenLyricsFeedProvider, (_, _) {})
        ..listen(widgetLyricsFeedProvider, (_, _) {});
      AppOpening.ended.then((_) {
        if (mounted) _startupPrompts.run();
      });
      ref.read(autoBackupProvider.notifier).check();
      // Once the start has settled.
      _updateExtensions = Timer(
        const Duration(seconds: 8),
        () => ref.read(extensionAutoUpdateProvider.notifier).check(),
      );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(_backSwipe);
    _lifecycle.dispose();
    _updateExtensions?.cancel();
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
    if (context.isMaterialLook) {
      openSettingsPage(
        context,
        const SettingsPageGround(child: SettingsPlacesRoot()),
      );
      return;
    }
    showMornyePageSheet<void>(
      context: context,
      builder: (_) => const SettingsScreen(),
    );
  }

  /// Goes where a notice or the downloads widget leads.
  Future<void> _openNotice(NoticeTap tap) async {
    if (!mounted) return;
    final player = ref.read(audioHandlerProvider);
    final repository = ref.read(libraryRepositoryProvider);
    switch ((tap.page, tap.button)) {
      case ('downloads', 'play'):
        final songs = await ref
            .read(extensionControllerProvider.notifier)
            .downloadedTracks(tap.count);
        if (songs.isNotEmpty) await player.playTracks(songs);
      case ('downloads', final button):
        if (button == 'retry') {
          ref.read(extensionControllerProvider.notifier).retryFailed();
        }
        _onNavTap(_Tab.library);
        // The library may be opening for the first time.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _libraryNavigator.currentState
            ?..popUntil((page) => page.isFirst)
            ..push(
              SteadyPageRoute<void>(
                builder: (_) => const ExtensionDownloadsScreen(),
              ),
            );
        });
      case ('library', 'play'):
        final songs = await repository.recentlyAdded(limit: tap.count);
        if (songs.isNotEmpty) await player.playTracks(songs);
      case ('library', _):
        _onNavTap(_Tab.library);
      case ('update', final button):
        final service = await ref.read(updateServiceProvider.future);
        final update = (await service.checkNow()).update;
        if (update == null || !mounted) return;
        await applyUpdateChoice(
          service,
          update,
          await showUpdateDialog(
            context,
            update,
            startNow: button == 'download' || button == 'install',
          ),
        );
    }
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
        SteadyPageRoute<void>(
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
    _showMessage(tr('Press back again to exit'), seconds: 2);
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
    ref.listen(extensionAutoUpdateProvider, (_, count) {
      _showMessage(
        count == 1
            ? tr('1 extension updated.')
            : tr('{count} extensions updated.', {'count': count}),
      );
    });
    ref.listen(
      settingsProvider.select((s) => s.detailedLogging),
      (_, on) => AppLog.instance.detailed = on,
    );
    ref.listen(openGroupProvider, (_, request) {
      if (request != null) _openGroup(request);
    });
    ref.listen(libraryRequestProvider, (_, _) {
      if (_current != _Tab.library) _onNavTap(_Tab.library);
      _libraryNavigator.currentState?.popUntil((page) => page.isFirst);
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
        _showMessage(
          tr('Scan cancelled. {scanned} tracks were read.', {
            'scanned': summary.scanned,
          }),
        );
      } else if (summary.scanned > 0 || summary.removed > 0) {
        _showMessage(
          tr(
            'Library updated: {scanned} added or changed, '
            '{removed} removed.',
            {'scanned': summary.scanned, 'removed': summary.removed},
          ),
        );
      } else if (summary.total == 0) {
        _showMessage(tr('No music was found on this device.'));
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
    final material = context.isMaterialLook;
    final destinations = [
      for (final tab in _tabs)
        switch (tab) {
          _Tab.home => NavigationDestination(
            icon: LookIcon(
              material ? Icons.home_outlined : CupertinoIcons.house_fill,
            ),
            selectedIcon: material ? const LookIcon(Icons.home_rounded) : null,
            label: tr('Home'),
          ),
          _Tab.library => NavigationDestination(
            icon: LookIcon(
              material
                  ? Icons.library_music_outlined
                  : CupertinoIcons.square_stack_fill,
            ),
            selectedIcon: material
                ? const LookIcon(Icons.library_music_rounded)
                : null,
            label: tr('Library'),
          ),
          _Tab.repo => NavigationDestination(
            icon: MornyeNavigationIcon(
              icon: material
                  ? Icons.extension_outlined
                  : CupertinoIcons.square_grid_2x2,
              badgeCount: extensionUpdates,
            ),
            label: tr('Repo'),
          ),
          _Tab.search => NavigationDestination(
            icon: LookIcon(CupertinoIcons.search),
            label: tr('Search'),
          ),
        },
    ];
    if (material) {
      // The app's mark lands on the chosen one as the app opens.
      for (final (index, tab) in destinations.indexed) {
        destinations[index] = NavigationDestination(
          icon: tab.icon,
          selectedIcon: OpeningSpot(
            place: OpeningPlace.tab,
            child: tab.selectedIcon ?? tab.icon,
          ),
          label: tab.label,
        );
      }
    }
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
    // the navigation and mini-player on screen. The holiday snow falls behind
    // a tab's own page only.
    Widget page(_Tab tab) => switch (tab) {
      _Tab.home => Navigator(
        key: _homeNavigator,
        observers: [_homeHeroes],
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => SnowPage(
            child: HomeScreen(
              onOpenSettings: _openSettings,
              onOpenLibrary: () => _onNavTap(_Tab.library),
            ),
          ),
        ),
      ),
      _Tab.library => Navigator(
        key: _libraryNavigator,
        observers: [_libraryHeroes],
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) =>
              SnowPage(child: LibraryScreen(onOpenSettings: _openSettings)),
        ),
      ),
      _Tab.repo => Navigator(
        key: _repoNavigator,
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => SnowPage(
            child: ExtensionRepoScreen(onOpenSettings: _openSettings),
          ),
        ),
      ),
      _Tab.search => Navigator(
        key: _searchNavigator,
        observers: [_searchHeroes],
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => SnowPage(
            child: SearchScreen(key: _search, onOpenSettings: _openSettings),
          ),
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
    final pages = [
      for (final (index, tab) in _tabs.indexed)
        KeyedSubtree(
          key: ValueKey('tab-${tab.name}'),
          child: RestingTheme(child: observeScroll(page(tab), index)),
        ),
    ];
    final pageView = MaterialTabs(
      index: selectedIndex,
      count: pages.length,
      animated: material,
      builder: (shown) =>
          LazyTabView(index: shown, next: selectedIndex, children: pages),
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
        child: _BarGround(
          minimum: material
              ? const EdgeInsets.symmetric(horizontal: 12)
              : const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: useNavigationRail
              ? const MiniPlayer()
              : ValueListenableBuilder<bool>(
                  valueListenable: _mornyeChrome,
                  builder: (context, collapsed, _) => MornyeBottomBar(
                    collapsed:
                        canMinimizeChrome &&
                        collapsed &&
                        !context.isMaterialLook,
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
        child: StillWhenCovered(
          child: ShellInFront(
            // In Material the pages step back while the player opens. It is
            // here in both looks, so changing the look keeps the pages.
            child: PageRecede(
              followsPlayer:
                  context.isMaterialLook &&
                  MaterialMotionScope.allows(context, MaterialMotionTier.high),
              fill: Theme.of(context).colorScheme.surface,
              child: scaffold,
            ),
          ),
        ),
      ),
    );
  }
}

/// What the bar and the mini-player stand on. In the Material look the page
/// fades into its own colour there.
class _BarGround extends ConsumerWidget {
  const _BarGround({required this.minimum, required this.child});

  final EdgeInsets minimum;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!context.isMaterialLook) {
      return SafeArea(top: false, minimum: minimum, child: child);
    }
    return FloatingChrome(
      blur: ref.watch(mornyeBlurEnabledProvider),
      child: SafeArea(
        top: false,
        minimum: minimum,
        child: Padding(
          padding: const EdgeInsets.only(bottom: FloatingChrome.bottomMargin),
          child: child,
        ),
      ),
    );
  }
}
