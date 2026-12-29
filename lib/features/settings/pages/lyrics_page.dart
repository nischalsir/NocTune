import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../third_party/mornye/settings_rows.dart';
import '../../extensions/extension_controller.dart';
import '../settings_controller.dart';
import '../settings_page_frame.dart';

/// How lyrics look and behave, and where they are found.
class LyricsPage extends ConsumerWidget {
  const LyricsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final controller = ref.read(settingsProvider.notifier);
    final online = ref.watch(
      extensionControllerProvider.select((state) => state.hasActiveLyrics),
    );
    return SettingsPageFrame(
      title: 'Lyrics',
      children: [
        const SettingsSectionHeader('Text'),
        SettingsGroup(
          children: [
            SettingsSliderRow(
              title: 'Lyrics text size',
              value: settings.lyricsScale,
              valueLabel: (value) => '${(value * 100).round()}%',
              min: SettingsController.minLyricsScale,
              max: SettingsController.maxLyricsScale,
              divisions: 16,
              lowLabel: 'Smaller',
              highLabel: 'Larger',
              trailing: IconButton(
                tooltip: 'Back to 100%',
                icon: const Icon(CupertinoIcons.arrow_counterclockwise),
                iconSize: 20,
                onPressed: settings.lyricsScale == 1
                    ? null
                    : () => controller.setLyricsScale(1),
              ),
              sample: _Sample(scale: settings.lyricsScale),
              onChanged: controller.setLyricsScale,
            ),
          ],
        ),
        const SettingsSectionHeader('While they are open'),
        SettingsGroup(
          children: [
            SettingsSwitchItem(
              title: 'Hide controls with lyrics',
              subtitle: 'After 5 seconds; a tap brings them back',
              value: settings.autoHideLyricsControls,
              onChanged: controller.setAutoHideLyricsControls,
            ),
            SettingsSwitchItem(
              title: 'Keep screen on with lyrics',
              subtitle: 'The screen stays lit while lyrics are open',
              value: settings.keepScreenOnLyrics,
              onChanged: controller.setKeepScreenOnLyrics,
            ),
          ],
        ),
        const SettingsSectionHeader('Sources'),
        SettingsSearchTarget(
          label: 'Where lyrics come from',
          child: SettingsInfoCard(
            title: 'Where lyrics come from',
            message:
                'First a file you imported, then an .lrc beside the track, '
                'then the audio file itself. '
                '${online ? 'When none of them has any, NocTune asks your lyrics '
                          'extension on the internet and keeps what it finds.' : 'Nothing is downloaded: no lyrics extension is on.'}',
          ),
        ),
      ],
    );
  }
}

/// Two lines of lyrics at the size chosen, the first one being sung.
class _Sample extends StatelessWidget {
  const _Sample({required this.scale});

  final double scale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.headlineLarge?.copyWith(
      fontSize: 24 * scale,
      height: 1.25,
    );
    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: theme.colorScheme.onSurface.withValues(alpha: .06),
          borderRadius: BorderRadius.circular(20),
        ),
        // The slider is the control for this text.
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('The line being sung', style: style),
              const SizedBox(height: 8),
              Text(
                'and the one after it',
                style: style?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: .4),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
