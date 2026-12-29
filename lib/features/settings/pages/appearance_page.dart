import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/device_profile.dart';
import '../../../core/theme/noc_palette.dart';
import '../../../third_party/mornye/glass_press.dart';
import '../../../third_party/mornye/home_layout.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../../third_party/spotiflac/mornye_chrome.dart';
import '../../home/home_layout_page.dart';
import '../../home/recommended_page.dart';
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
    return SettingsPageFrame(
      title: 'Appearance',
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: _Preview(),
        ),
        const SettingsSectionHeader('Colour'),
        SettingsGroup(
          children: [
            SettingsSwitchItem(
              title: 'Match the cover art',
              subtitle: 'The accent follows the playing track’s artwork',
              value: settings.accentFromCover,
              onChanged: controller.setAccentFromCover,
            ),
            _AccentRow(
              title: settings.accentFromCover
                  ? 'Accent when nothing is playing'
                  : 'Accent colour',
              selected: settings.accent,
              onChanged: controller.setAccent,
            ),
            SettingsSliderRow(
              title: 'Glass clarity',
              description:
                  'How much shows through the navigation bar and the buttons '
                  'here. Words on the glass stay readable.',
              sample: const _GlassSample(),
              value: settings.navigationGlassClarity,
              valueLabel: (value) => '${(value * 100).round()}%',
              min: AppSettings.minGlassClarity,
              max: 1,
              divisions: 15,
              lowLabel: 'Frosted',
              highLabel: 'Clear',
              onChanged: controller.setNavigationGlassClarity,
            ),
          ],
        ),
        if (settings.navigationGlassClarity >= .9)
          const SettingsInfoCard(
            message: 'Very clear glass can be harder to read over busy covers.',
          ),
        const SettingsSectionHeader('Theme'),
        SettingsGroup(
          children: [
            SettingsSegmentedRow(
              labels: const ['System', 'Light', 'Dark'],
              selectedIndex: settings.themeMode.index,
              onChanged: (index) =>
                  controller.setThemeMode(ThemeMode.values[index]),
            ),
          ],
        ),
        const SettingsSectionHeader('Text and size'),
        SettingsGroup(
          children: [
            _InterfaceSizeRow(
              value: settings.interfaceScale,
              onChanged: controller.setInterfaceScale,
            ),
            SettingsSwitchItem(
              title: 'Use system font',
              subtitle: 'Your phone’s own typeface in place of the app’s',
              value: settings.systemFont,
              onChanged: controller.setSystemFont,
            ),
          ],
        ),
        const SettingsSectionHeader('Motion and effects'),
        SettingsGroup(
          children: [
            SettingsSwitchItem(
              title: 'Lighter effects',
              subtitle:
                  'Less blur and background motion, for smoother scrolling '
                  'on older phones',
              value: ref.watch(lightEffectsProvider),
              onChanged: controller.setLightEffects,
            ),
            SettingsSliderRow(
              title: 'Animation speed',
              description: 'Lyrics and the seek bar keep time with the song.',
              value: settings.animationSpeed,
              valueLabel: _speedLabel,
              min: AppSettings.minAnimationSpeed,
              max: AppSettings.maxAnimationSpeed,
              divisions: 6,
              lowLabel: 'Slower',
              highLabel: 'Faster',
              onChanged: controller.setAnimationSpeed,
            ),
          ],
        ),
        const SettingsSectionHeader('Layout'),
        SettingsGroup(
          children: [
            if (phone)
              SettingsSwitchItem(
                title: 'Hide status bar',
                subtitle:
                    'Swipe down from the top of the screen to see it for a '
                    'moment',
                value: settings.hideStatusBar,
                onChanged: controller.setHideStatusBar,
              ),
            SettingsSwitchItem(
              title: 'Fold the navigation bar',
              subtitle: 'Tucks the tabs away as you scroll down',
              value: settings.foldNavigationOnScroll,
              onChanged: controller.setFoldNavigationOnScroll,
            ),
            if (ref.watch(hasRecommendationsProvider))
              SettingsSwitchItem(
                title: 'Recommended for you',
                subtitle: 'Show songs like the ones you play on Home',
                value: settings.homeLayout.shows(HomePart.recommended),
                onChanged: (shown) => controller.setHomeLayout(
                  settings.homeLayout.withVisible(HomePart.recommended, shown),
                ),
              ),
            SettingsItem(
              title: 'Edit Home',
              subtitle: 'Which sections show, and in what order',
              onTap: () => openSettingsPage(context, const HomeLayoutPage()),
            ),
          ],
        ),
      ],
    );
  }
}

String _speedLabel(double value) =>
    '${value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '')}×';

/// The size of everything. It changes as the slider is let go: the slider
/// would otherwise move away under the finger.
class _InterfaceSizeRow extends StatefulWidget {
  const _InterfaceSizeRow({required this.value, required this.onChanged});

  final double value;
  final ValueChanged<double> onChanged;

  @override
  State<_InterfaceSizeRow> createState() => _InterfaceSizeRowState();
}

class _InterfaceSizeRowState extends State<_InterfaceSizeRow> {
  late double _value = widget.value;

  @override
  void didUpdateWidget(_InterfaceSizeRow old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _value = widget.value;
  }

  @override
  Widget build(BuildContext context) => SettingsSliderRow(
    title: 'Interface size',
    description: 'Text, buttons and covers together.',
    value: _value,
    valueLabel: (value) => '${(value * 100).round()}%',
    min: AppSettings.minInterfaceScale,
    max: AppSettings.maxInterfaceScale,
    divisions: 10,
    lowLabel: 'Smaller',
    highLabel: 'Larger',
    onChanged: (value) => setState(() => _value = value),
    onChangeEnd: widget.onChanged,
  );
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
                'Library',
                style: theme.textTheme.headlineLarge?.copyWith(
                  letterSpacing: -0.7,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Icon(
                    CupertinoIcons.music_note,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text('NocTune', style: theme.textTheme.bodyLarge),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              MornyeTabBar(
                destinations: const [
                  NavigationDestination(
                    icon: Icon(CupertinoIcons.house_fill),
                    label: 'Home',
                  ),
                  NavigationDestination(
                    icon: Icon(CupertinoIcons.square_stack_fill),
                    label: 'Library',
                  ),
                  NavigationDestination(
                    icon: Icon(CupertinoIcons.search),
                    label: 'Search',
                  ),
                ],
                selectedIndex: 1,
                onSelected: (_) {},
                blurEnabled: false,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The accents as round swatches, the chosen one ticked.
class _AccentRow extends StatelessWidget {
  const _AccentRow({
    required this.title,
    required this.selected,
    required this.onChanged,
  });

  final String title;
  final NocAccent selected;
  final ValueChanged<NocAccent> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return SettingsSearchTarget(
      label: 'Accent colour',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.bodyLarge),
            const SizedBox(height: 2),
            Text(
              selected.label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final accent in NocAccent.values)
                  _Swatch(
                    label: accent.label,
                    color: dark ? accent.onDark : accent.onLight,
                    selected: accent == selected,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onChanged(accent);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    excludeFromSemantics: true,
    child: Semantics(
      label: label,
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: MornyeGlassPress(
        radius: 24,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            width: 48,
            height: 48,
            padding: EdgeInsets.all(selected ? 4 : 6),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                width: 2,
                color: color.withValues(alpha: selected ? 1 : 0),
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
              child: selected
                  ? Icon(
                      CupertinoIcons.check_mark,
                      size: 18,
                      color: color.computeLuminance() > .45
                          ? Colors.black
                          : Colors.white,
                    )
                  : null,
            ),
          ),
        ),
      ),
    ),
  );
}

/// A piece of glass over colours, as clear as the slider under it says.
class _GlassSample extends StatelessWidget {
  const _GlassSample();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              theme.colorScheme.primary,
              const Color(0xff277f94),
              const Color(0xffc69756),
            ],
          ),
        ),
        child: MornyeGlassPanel(
          radius: 22,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.music_note_2,
                  color: theme.colorScheme.onSurface,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Now playing',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
