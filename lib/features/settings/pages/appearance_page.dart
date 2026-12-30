import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/device_profile.dart';
import '../../../core/kept_options.dart';
import '../../../core/language.dart';
import '../../../core/theme/app_look.dart';
import '../../../core/theme/noc_palette.dart';
import '../../../core/theme/noc_theme.dart';
import '../../../core/tr.dart';
import '../../../third_party/mornye/frame_boost.dart';
import '../../../third_party/mornye/app_icon/app_icon_setting.dart';
import '../../../third_party/mornye/custom_font.dart';
import '../../../third_party/mornye/home_layout.dart';
import '../../../third_party/mornye/material/floating_navigation_bar.dart';
import '../../../third_party/mornye/material/look_icon.dart';
import '../../../third_party/mornye/seasonal_decoration.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../../third_party/mornye/slider.dart';
import '../../../third_party/spotiflac/mornye_chrome.dart';
import '../../../third_party/spotiflac/runtime_profile_provider.dart';
import '../../home/home_layout_page.dart';
import '../../home/recommended_page.dart';
import '../../library/library_view.dart';
import '../../search/search_sleeves.dart' show coverSearchOption;
import '../settings_controller.dart';
import '../settings_page_frame.dart';

/// Colour, theme, effects and where things are.
class AppearancePage extends ConsumerWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);
    final phone =
        defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
    final kept = ref.watch(keptOptionsProvider);
    final options = ref.read(keptOptionsProvider.notifier);
    final look = kept.named(lookOption, AppLook.values);
    final glass = look == AppLook.glass;
    bool shows(SettingsPart part) => SettingsPartScope.shows(context, part);
    return SettingsPageFrame(
      title: tr('Appearance'),
      children: [
        if (shows(SettingsPart.theme)) ...[
          SettingsSectionHeader(tr('Style')),
          SettingsGroup(
            children: [
              SettingsChoiceItem(
                icon: CupertinoIcons.drop,
                title: tr('Glass'),
                selected: glass,
                onTap: () => options.set(lookOption, AppLook.glass.name),
              ),
              SettingsChoiceItem(
                icon: Icons.palette_outlined,
                title: tr('Material'),
                selected: !glass,
                onTap: () => options.set(lookOption, AppLook.material.name),
              ),
            ],
          ),
          // A place of Settings has a picture of its own.
          if (SettingsPartScope.maybeOf(context) == null)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: _Preview(),
            ),
          SettingsSectionHeader(tr('Color')),
          if (!glass) ...[
            SettingsGroup(
              children: [
                SettingsSwitchItem(
                  title: tr('Dynamic color'),
                  subtitle: tr('Use colors from your wallpaper'),
                  value: kept.of(wallpaperColorsOption),
                  onChanged: (on) => options.set(wallpaperColorsOption, on),
                ),
              ],
            ),
            if (SettingsPartScope.maybeOf(context)?.only == null &&
                (!kept.of(wallpaperColorsOption) ||
                    ref.watch(wallpaperColorsProvider) == null))
              _SeedPicker(
                selected: kept.of(seedColorOption),
                onChanged: (seed) => options.set(seedColorOption, seed),
              ),
          ] else
            SettingsGroup(
              children: [
                _AccentPicker(
                  selected: settings.accent,
                  onChanged: controller.setAccent,
                ),
                SettingsSwitchItem(
                  title: tr('Match the cover art'),
                  subtitle: tr(
                    'The accent follows the playing track’s artwork',
                  ),
                  value: settings.accentFromCover,
                  onChanged: controller.setAccentFromCover,
                ),
                const _GlassClarity(),
                SettingsSwitchItem(
                  title: tr('Full Liquid Glass'),
                  subtitle: tr(
                    'Refract the backdrop behind the navigation bar and mini '
                    'player on supported renderers.',
                  ),
                  value: settings.fullLiquidGlass,
                  onChanged: controller.setFullLiquidGlass,
                ),
                SettingsSwitchItem(
                  title: tr('Glass outlines'),
                  subtitle: tr(
                    'Show decorative edges around glass. Turning this off keeps '
                    'blur and refraction.',
                  ),
                  value: settings.glassOutlines,
                  onChanged: controller.setGlassOutlines,
                ),
              ],
            ),
          const AppIconSetting(),
          SettingsSectionHeader(tr('Theme')),
          SettingsGroup(
            children: [
              SettingsSegmentedRow(
                title: SettingsPartScope.maybeOf(context) == null
                    ? null
                    : tr('Theme'),
                labels: [tr('System'), tr('Light'), tr('Dark')],
                selectedIndex: settings.themeMode.index,
                onChanged: (index) =>
                    controller.setThemeMode(ThemeMode.values[index]),
              ),
              if (!glass && Theme.of(context).brightness == Brightness.light)
                SettingsSwitchItem(
                  title: tr('Softer background'),
                  subtitle: tr('A little less bright than white'),
                  value: kept.of(softLightOption),
                  onChanged: (on) => options.set(softLightOption, on),
                ),
              if (!glass && Theme.of(context).brightness == Brightness.dark)
                SettingsSwitchItem(
                  title: tr('AMOLED dark'),
                  subtitle: tr('Pure black background'),
                  value: kept.of(pureBlackOption),
                  onChanged: (on) => options.set(pureBlackOption, on),
                ),
            ],
          ),
        ],
        if (shows(SettingsPart.text)) ...[
          SettingsGroup(
            children: [
              SettingsSwitchItem(
                title: tr('Use system font'),
                subtitle: tr(
                  'Use your device’s default typeface for app text.',
                ),
                value: settings.systemFont,
                onChanged: controller.setSystemFont,
              ),
              SettingsSwitchItem(
                title: tr('Hero animations'),
                subtitle: tr(
                  'Fly covers between screens, e.g. when opening an album',
                ),
                value: settings.heroAnimations,
                onChanged: controller.setHeroAnimations,
              ),
              _PercentSlider(
                title: tr('Animation speed'),
                description: tr(
                  'How fast pages, sheets and controls move. Lyrics keep time '
                  'with the song.',
                ),
                lowLabel: tr('Slower'),
                highLabel: tr('Faster'),
                min: AppSettings.minAnimationSpeed,
                max: AppSettings.maxAnimationSpeed,
                divisions: 6,
                saved: settings.animationSpeed,
                onCommitted: controller.setAnimationSpeed,
              ),
              if (ref.watch(frameBoostSupportedProvider))
                SettingsSwitchItem(
                  title: tr('Performance mode'),
                  subtitle: tr(
                    'Asks the device for more speed while something moves. '
                    'Pauses in Battery Saver.',
                  ),
                  value: settings.performanceMode,
                  onChanged: controller.setPerformanceMode,
                ),
              const _CustomFontRow(),
              SettingsSwitchItem(
                title: tr('Always use blur effects'),
                subtitle: tr(
                  'Enable the navigation bar blur even on devices where it is '
                  'off by default. May cost performance.',
                ),
                value: settings.forceBlur,
                onChanged: controller.setForceBlur,
              ),
              SettingsSwitchItem(
                title: tr('Lighter effects'),
                subtitle: tr(
                  'Less blur and background motion, for smoother scrolling '
                  'on older phones',
                ),
                value: ref.watch(lightEffectsProvider),
                onChanged: controller.setLightEffects,
              ),
            ],
          ),
          SettingsSectionHeader(tr('Language')),
          const SettingsGroup(children: [_LanguageRow()]),
        ],
        if (shows(SettingsPart.layout)) ...[
          SettingsSectionHeader(tr('Layout')),
          SettingsGroup(
            children: [
              _PercentSlider(
                title: tr('Interface size'),
                description: tr(
                  'Makes everything in the app smaller or larger. Smaller '
                  'sizes also make buttons smaller to tap.',
                ),
                lowLabel: tr('Smaller'),
                highLabel: tr('Larger'),
                min: AppSettings.minInterfaceScale,
                max: AppSettings.maxInterfaceScale,
                divisions: 10,
                saved: settings.interfaceScale,
                onCommitted: controller.setInterfaceScale,
              ),
              if (phone)
                SettingsSwitchItem(
                  title: tr('Hide status bar'),
                  subtitle: tr(
                    'Swipe down from the top of the screen to see it for a '
                    'moment',
                  ),
                  value: settings.hideStatusBar,
                  onChanged: controller.setHideStatusBar,
                ),
              // In its season, where it snows.
              if (!glass && ref.watch(holidaySeasonProvider))
                SettingsSwitchItem(
                  title: tr('Holiday snow'),
                  subtitle: tr('A light snowfall from 15 December to 7 January'),
                  value: ref.watch(
                    keptOptionsProvider.select(
                      (kept) => kept.of(holidaySnowOption),
                    ),
                  ),
                  onChanged: (on) => ref
                      .read(keptOptionsProvider.notifier)
                      .set(holidaySnowOption, on),
                ),
              // The Material look's bar doesn't fold.
              if (glass)
                SettingsSwitchItem(
                  title: tr('Fold the navigation bar'),
                  subtitle: tr('Tucks the tabs away as you scroll down'),
                  value: settings.foldNavigationOnScroll,
                  onChanged: controller.setFoldNavigationOnScroll,
                ),
              SettingsSegmentedRow(
                title: tr('Library view'),
                labels: [tr('List'), tr('Grid')],
                selectedIndex: ref.watch(songsAsCoversProvider) ? 1 : 0,
                onChanged: (index) => setSongsAsCovers(ref, index == 1),
              ),
              if (ref.watch(hasRecommendationsProvider))
                SettingsSwitchItem(
                  title: tr('Recommended for you'),
                  subtitle: tr('Show songs like the ones you play on Home'),
                  value: settings.homeLayout.shows(HomePart.recommended),
                  onChanged: (shown) => controller.setHomeLayout(
                    settings.homeLayout.withVisible(
                      HomePart.recommended,
                      shown,
                    ),
                  ),
                ),
              SettingsItem(
                title: tr('Edit Home'),
                subtitle: tr('Which sections show, and in what order'),
                onTap: () => openSettingsPage(context, const HomeLayoutPage()),
              ),
            ],
          ),
          if (!glass) ...[
            SettingsSectionHeader(tr('Search')),
            SettingsGroup(
              children: [
                SettingsSwitchItem(
                  key: const ValueKey('cover-search'),
                  title: tr('Search as covers'),
                  subtitle: tr(
                    'Show search results as a stack of covers instead of a '
                    'list',
                  ),
                  value: kept.of(coverSearchOption),
                  onChanged: (on) => options.set(coverSearchOption, on),
                ),
              ],
            ),
          ],
        ],
      ],
    );
  }
}

/// A slider for a factor shown as a percentage. It changes as the slider is
/// let go: the slider would otherwise move away under the finger.
class _PercentSlider extends StatefulWidget implements SettingsLabelled {
  const _PercentSlider({
    required this.title,
    required this.description,
    required this.lowLabel,
    required this.highLabel,
    required this.min,
    required this.max,
    required this.divisions,
    required this.saved,
    required this.onCommitted,
  });

  @override
  final String title;
  final String description;
  final String lowLabel;
  final String highLabel;
  final double min;
  final double max;
  final int divisions;
  final double saved;
  final ValueChanged<double> onCommitted;

  @override
  State<_PercentSlider> createState() => _PercentSliderState();
}

class _PercentSliderState extends State<_PercentSlider> {
  double? _draft;

  @override
  Widget build(BuildContext context) => SettingsSliderRow(
    title: widget.title,
    description: widget.description,
    value: _draft ?? widget.saved,
    valueLabel: (value) => '${(value * 100).round()}%',
    min: widget.min,
    max: widget.max,
    divisions: widget.divisions,
    lowLabel: widget.lowLabel,
    highLabel: widget.highLabel,
    onChanged: (value) => setState(() => _draft = value),
    onChangeEnd: (value) {
      widget.onCommitted(value);
      setState(() => _draft = null);
    },
  );
}

/// The language of the app's own words.
class _LanguageRow extends ConsumerWidget implements SettingsLabelled {
  const _LanguageRow();

  @override
  String get title => tr('App Language');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(
      keptOptionsProvider.select((kept) => kept.of(languageOption)),
    );
    final system = tr('System Default');
    return SettingsItem(
      title: tr('App Language'),
      subtitle: appLanguages[chosen] ?? system,
      onTap: () async {
        final picked = await showSettingsChoices<String>(
          context,
          title: tr('App Language'),
          selected: chosen,
          choices: [
            for (final MapEntry(key: code, value: name) in {
              systemLanguage: system,
              ...appLanguages,
            }.entries)
              (value: code, icon: null, title: name, subtitle: null),
          ],
        );
        if (picked != null) {
          ref.read(keptOptionsProvider.notifier).set(languageOption, picked);
        }
      },
    );
  }
}

/// A font file of the user's own for the app's text.
class _CustomFontRow extends ConsumerStatefulWidget
    implements SettingsLabelled {
  const _CustomFontRow();

  @override
  String get title => tr('Custom font');

  @override
  ConsumerState<_CustomFontRow> createState() => _CustomFontRowState();
}

class _CustomFontRowState extends ConsumerState<_CustomFontRow> {
  bool _importing = false;

  Future<void> _import() async {
    setState(() => _importing = true);
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['ttf', 'otf'],
      );
      if (file == null || !mounted) return;
      final id = await CustomFont.import(await file.readAsBytes());
      customFontFamily = await CustomFont.restore(id);
      if (!mounted) return;
      ref.read(settingsProvider.notifier).setCustomFont(id, file.name);
    } on Exception {
      if (mounted) {
        showSettingsMessage(
          context,
          tr(
            'Could not load this font. Choose a valid TTF or OTF file up to '
            '10 MB.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final (id, name) = ref.watch(
      settingsProvider.select((s) => (s.customFont, s.customFontName)),
    );
    return SettingsItem(
      title: tr('Custom font'),
      subtitle: id.isEmpty
          ? tr(
              'Import a TTF or OTF file (up to 10 MB). Overrides the theme and '
              'system font.',
            )
          : name,
      onTap: _importing ? null : _import,
      trailing: _importing
          ? const SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : id.isEmpty
          ? const LookIcon(CupertinoIcons.add, size: 22)
          : IconButton(
              tooltip: tr('Use theme font'),
              onPressed: () {
                customFontFamily = null;
                ref.read(settingsProvider.notifier).setCustomFont('', '');
              },
              icon: const LookIcon(CupertinoIcons.xmark, size: 20),
            ),
    );
  }
}

/// A page of the app in small, in the colours chosen below it.
class _Preview extends StatelessWidget {
  const _Preview();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExcludeSemantics(
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Library'),
                style: theme.textTheme.headlineLarge?.copyWith(
                  letterSpacing: -0.7,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  LookIcon(
                    CupertinoIcons.music_note,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      tr('NocTune'),
                      style: theme.textTheme.bodyLarge,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              (context.isMaterialLook ? _materialBar : _glassBar)([
                NavigationDestination(
                  icon: context.isMaterialLook
                      ? const LookIcon(Icons.home_outlined)
                      : const LookIcon(CupertinoIcons.house_fill),
                  label: tr('Home'),
                ),
                NavigationDestination(
                  icon: context.isMaterialLook
                      ? const LookIcon(Icons.library_music_rounded)
                      : const LookIcon(CupertinoIcons.square_stack_fill),
                  label: tr('Library'),
                ),
                NavigationDestination(
                  icon: LookIcon(CupertinoIcons.search),
                  label: tr('Search'),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _glassBar(List<NavigationDestination> destinations) => MornyeTabBar(
  destinations: destinations,
  selectedIndex: 1,
  onSelected: (_) {},
  blurEnabled: false,
);

Widget _materialBar(List<NavigationDestination> destinations) =>
    FloatingNavigationBar(
      destinations: destinations,
      selectedIndex: 1,
      onDestinationSelected: (_) {},
      blur: false,
    );

/// The colours the Material look can be made from, each as the four fills it
/// gives. Mornye's palette, with NocTune's red first.
class _SeedPicker extends StatelessWidget {
  const _SeedPicker({required this.selected, required this.onChanged});

  final int selected;
  final ValueChanged<int> onChanged;

  static const _seeds = [
    (0xFFBA1A1A, 'Red'),
    (0xFF1DB954, 'Green'),
    (0xFF6750A4, 'Purple'),
    (0xFF0061A4, 'Blue'),
    (0xFF006E1C, 'Dark green'),
    (0xFF984061, 'Pink'),
    (0xFF7D5260, 'Mauve'),
    (0xFF006874, 'Teal'),
  ];

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
    child: Row(
      spacing: 12,
      children: [
        for (final (seed, name) in _seeds)
          Semantics(
            button: true,
            selected: seed == selected,
            label: tr(name),
            child: GestureDetector(
              onTap: () => onChanged(seed),
              child: _swatch(context, seed),
            ),
          ),
      ],
    ),
  );

  Widget _swatch(BuildContext context, int seed) {
    final scheme = ColorScheme.fromSeed(
      seedColor: Color(seed),
      brightness: Theme.of(context).brightness,
    );
    Widget half(Color start, Color end) => Expanded(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: ColoredBox(color: start)),
          Expanded(child: ColoredBox(color: end)),
        ],
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox.square(
        dimension: 64,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Column(
              children: [
                half(scheme.primaryContainer, scheme.tertiaryContainer),
                half(scheme.secondaryContainer, scheme.surfaceContainer),
              ],
            ),
            if (seed == selected)
              CircleAvatar(
                radius: 12,
                backgroundColor: Colors.white,
                child: LookIcon(Icons.check, size: 16, color: Color(seed)),
              ),
          ],
        ),
      ),
    );
  }
}

/// The accents as round swatches in one row, the chosen one ticked.
class _AccentPicker extends StatelessWidget {
  const _AccentPicker({required this.selected, required this.onChanged});

  final NocAccent selected;
  final ValueChanged<NocAccent> onChanged;

  static const double _full = 48;
  static const double _smallest = 36;

  @override
  Widget build(BuildContext context) => SettingsSearchTarget(
    label: tr('Accent color'),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final count = NocAccent.values.length;
          final width = constraints.maxWidth;
          final roomy = width >= count * _full + (count - 1) * 8;
          // A phone is a little too narrow for seven full swatches: shrink
          // them to one row rather than leave the last one on its own.
          final size = roomy
              ? _full
              : ((width - (count - 1) * 6) / count).clamp(_smallest, _full);
          final swatches = [
            for (final accent in NocAccent.values)
              _swatch(context, accent, size),
          ];
          if (size * count > width) {
            return Wrap(spacing: 8, runSpacing: 8, children: swatches);
          }
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: swatches,
          );
        },
      ),
    ),
  );

  Widget _swatch(BuildContext context, NocAccent accent, double size) {
    final color = Theme.of(context).brightness == Brightness.dark
        ? accent.onDark
        : accent.onLight;
    final foreground =
        ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : Colors.black;
    return Semantics(
      selected: selected == accent,
      child: IconButton(
        tooltip: accent.label,
        onPressed: () => onChanged(accent),
        style: IconButton.styleFrom(
          backgroundColor: color,
          foregroundColor: foreground,
          minimumSize: Size.square(size),
          fixedSize: Size.square(size),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: selected == accent
            ? const LookIcon(CupertinoIcons.check_mark, size: 22)
            : const SizedBox.square(dimension: 24),
      ),
    );
  }
}

/// How much shows through the glass, with a piece of it over colours.
class _GlassClarity extends ConsumerWidget {
  const _GlassClarity();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clarity = ref.watch(
      settingsProvider.select((s) => s.navigationGlassClarity),
    );
    final theme = Theme.of(context);
    final note = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    // Match the renderer's policy without changing the stored value.
    final contrastBlocked = ref.watch(
      mornyeGlassContrastBlockedProvider(MediaQuery.highContrastOf(context)),
    );
    final adjustable = !contrastBlocked && ref.watch(mornyeBlurEnabledProvider);
    return SettingsSearchTarget(
      label: tr('Glass clarity'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Glass clarity'), style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              tr(
                'Adjust transparency in menus and navigation. Text contrast is '
                'preserved.',
              ),
              style: theme.textTheme.bodySmall,
            ),
            if (!adjustable) ...[
              const SizedBox(height: 8),
              Text(
                contrastBlocked
                    ? tr(
                        'Your system requests increased contrast, so glass stays '
                        'opaque. Turn on “Always use blur effects” to use '
                        'glass anyway; text contrast is preserved.',
                      )
                    : tr(
                        'Glass is opaque on this device. Turn on “Always use '
                        'blur effects” to adjust clarity.',
                      ),
                style: note,
              ),
            ],
            const SizedBox(height: 16),
            const _GlassSample(),
            MornyeSlider(
              value: clarity,
              divisions: 20,
              label: '${(clarity * 100).round()}%',
              onChanged: adjustable
                  ? ref
                        .read(settingsProvider.notifier)
                        .setNavigationGlassClarity
                  : null,
            ),
            Row(
              children: [
                Expanded(
                  child: Text(tr('Tinted'), style: theme.textTheme.bodySmall),
                ),
                Expanded(
                  child: Text(
                    tr('Clear'),
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            if (adjustable && clarity >= .9) ...[
              const SizedBox(height: 8),
              Text(
                tr(
                  'Very clear glass may use more power and feel less smooth on '
                  'older devices. Lower clarity if needed.',
                ),
                style: note,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A piece of glass over colours, as clear as the slider under it says.
class _GlassSample extends StatelessWidget {
  const _GlassSample();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExcludeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                for (final color in [
                  theme.colorScheme.primary,
                  const Color(0xff277f94),
                  const Color(0xffc69756),
                ])
                  // Preview light glass over a light backdrop, as in the app.
                  // Dense sample colors make white glass look gray.
                  theme.brightness == Brightness.light
                      ? Color.lerp(Colors.white, color, 0.4)!
                      : color,
              ],
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: MornyeGlassPanel(
              radius: 22,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    const LookIcon(CupertinoIcons.music_note_2),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        tr('NocTune'),
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    const LookIcon(CupertinoIcons.play_fill),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
