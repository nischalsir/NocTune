import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/providers.dart';
import '../../core/tr.dart';
import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../playback/autoplay_learning.dart';
import '../rewind/rewind.dart';
import '../startup/startup_prompts.dart';
import '../startup/update_dialog.dart';
import 'settings_page_frame.dart';

/// Asks before something that can't simply be undone. True to go ahead.
Future<bool> confirmSetting(
  BuildContext context, {
  required String title,
  required List<String> message,
  required String confirm,
  bool destructive = true,
}) async =>
    await showNocDialog<bool>(
      context,
      builder: (context) => NocDialogCard(
        title: title,
        actions: [
          PillButton(
            label: confirm,
            destructive: destructive,
            filled: !destructive,
            onTap: () => Navigator.of(context).pop(true),
          ),
          PillButton(
            label: tr('Cancel'),
            onTap: () => Navigator.of(context).pop(false),
          ),
        ],
        children: [
          for (final (index, paragraph) in message.indexed) ...[
            if (index > 0) const SizedBox(height: 8),
            Text(paragraph, style: Theme.of(context).textTheme.bodyMedium),
          ],
        ],
      ),
    ) ??
    false;

/// Opens [url] in the app it belongs to, or shows [fallback], which says
/// where to find it by hand.
Future<void> openSettingsLink(
  BuildContext context,
  String url, {
  required String fallback,
}) async {
  var opened = false;
  try {
    opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
  } on Exception {
    opened = false;
  }
  if (!opened && context.mounted) showSettingsMessage(context, fallback);
}

/// Asks, then forgets everything that was played.
Future<void> clearListeningHistory(BuildContext context, WidgetRef ref) async {
  final confirmed = await confirmSetting(
    context,
    title: tr('Clear listening history?'),
    message: [
      tr(
        'This resets every play count, the listening time and the recent, most '
        'played and top lists on the home screen, and what autoplay '
        "learned from your listening. It can't be undone.",
      ),
      tr('Your music, favourites and playlists are not touched.'),
    ],
    confirm: tr('Clear history'),
  );
  if (!confirmed || !context.mounted) return;
  final learning = ref.read(autoplayLearningProvider);
  ref.read(onlinePlaysProvider).clear();
  await ref.read(libraryRepositoryProvider).clearListeningHistory();
  await learning?.reset();
  if (context.mounted) ref.invalidate(listeningDaysProvider);
  if (context.mounted) {
    showSettingsMessage(context, tr('Listening history cleared.'));
  }
}

/// The row that clears the listening history, once the user is sure.
class ClearHistoryItem extends ConsumerWidget {
  const ClearHistoryItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsItem(
    icon: CupertinoIcons.trash,
    iconColor: Theme.of(context).colorScheme.error,
    title: tr('Clear listening history'),
    titleColor: Theme.of(context).colorScheme.error,
    subtitle: tr('Resets play counts and the home screen lists'),
    showChevron: false,
    onTap: () => clearListeningHistory(context, ref),
  );
}

/// The row that looks for a newer release now.
class CheckForUpdatesItem extends ConsumerStatefulWidget {
  const CheckForUpdatesItem({super.key});

  @override
  ConsumerState<CheckForUpdatesItem> createState() =>
      _CheckForUpdatesItemState();
}

class _CheckForUpdatesItemState extends ConsumerState<CheckForUpdatesItem> {
  bool _checking = false;

  Future<void> _check() async {
    setState(() => _checking = true);
    final service = await ref.read(updateServiceProvider.future);
    final result = await service.checkNow();
    if (!mounted) return;
    setState(() => _checking = false);
    final update = result.update;
    if (update == null) {
      showSettingsMessage(
        context,
        result.checked
            ? tr('NocTune is up to date.')
            : tr(
                "Couldn't check for updates. Check your connection and try "
                'again.',
              ),
      );
      return;
    }
    final choice = await showUpdateDialog(context, update);
    await applyUpdateChoice(service, update, choice);
  }

  @override
  Widget build(BuildContext context) => SettingsItem(
    title: tr('Check for updates now'),
    subtitle: _checking ? tr('Checking…') : tr('Looks for a newer release now'),
    busy: _checking,
    showChevron: false,
    onTap: _check,
  );
}

/// Asks before the volume goes over [level], from 0 to 1.
Future<bool> confirmLoudVolume(BuildContext context, double level) =>
    confirmSetting(
      context,
      title: tr('Turn the volume up?'),
      message: [
        tr(
          'Volume above {level}% may hurt your hearing. Do you '
          'want to continue?',
          {'level': (level * 100).round()},
        ),
      ],
      confirm: tr('Continue'),
      destructive: false,
    );
