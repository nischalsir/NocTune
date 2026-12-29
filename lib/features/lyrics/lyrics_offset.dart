import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';

const _keyPrefix = 'lyrics_offset_';

/// Furthest the lyrics of a track can be nudged either way.
const kMaxLyricsOffsetMs = 5000;

/// Per-track corrections to lyric timing, in milliseconds, saved on the
/// device. Positive shows lyrics earlier. The state holds the offsets
/// changed since launch; everything else is read from storage.
class LyricsOffsetController extends Notifier<Map<int, int>> {
  @override
  Map<int, int> build() => const {};

  void set(int trackId, int milliseconds) {
    final value = milliseconds.clamp(-kMaxLyricsOffsetMs, kMaxLyricsOffsetMs);
    final prefs = ref.read(sharedPreferencesProvider);
    if (value == 0) {
      prefs.remove('$_keyPrefix$trackId');
    } else {
      prefs.setInt('$_keyPrefix$trackId', value);
    }
    state = {...state, trackId: value};
  }
}

final lyricsOffsetProvider =
    NotifierProvider<LyricsOffsetController, Map<int, int>>(
      LyricsOffsetController.new,
    );

/// The timing correction saved for one track, zero if there is none.
final lyricsOffsetOfProvider = Provider.family<int, int>(
  (ref, trackId) =>
      ref.watch(lyricsOffsetProvider)[trackId] ??
      ref.watch(sharedPreferencesProvider).getInt('$_keyPrefix$trackId') ??
      0,
);

/// Lets the user nudge when lyrics are highlighted for one track. The seek
/// bar and playback are unaffected.
Future<void> showLyricsOffsetDialog(BuildContext context, int trackId) =>
    showNocDialog<void>(
      context,
      builder: (_) => _LyricsOffsetDialog(trackId: trackId),
    );

class _LyricsOffsetDialog extends ConsumerWidget {
  const _LyricsOffsetDialog({required this.trackId});

  final int trackId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offset = ref.watch(lyricsOffsetOfProvider(trackId));
    final controller = ref.read(lyricsOffsetProvider.notifier);
    final text = Theme.of(context).textTheme;

    Widget step(String label, int delta) => Expanded(
      child: PillButton(
        label: label,
        onTap: () => controller.set(trackId, offset + delta),
      ),
    );

    return NocDialogCard(
      title: 'Lyrics sync offset',
      actions: [
        PillButton(
          label: 'Done',
          filled: true,
          onTap: () => Navigator.of(context).pop(),
        ),
        PillButton(
          icon: Icons.refresh,
          label: 'Reset',
          onTap: offset == 0 ? null : () => controller.set(trackId, 0),
        ),
      ],
      children: [
        const Text(
          "Nudges the highlight when a file's timestamps run early or "
          'late. + shows lyrics early (fixes late lyrics), − delays '
          'them. The seek bar is unaffected.',
        ),
        const SizedBox(height: 8),
        Center(
          child: Text(
            offset == 0 ? '0 ms (off)' : '${offset > 0 ? '+' : ''}$offset ms',
            style: text.titleMedium,
          ),
        ),
        Slider(
          value: offset.toDouble(),
          min: -kMaxLyricsOffsetMs.toDouble(),
          max: kMaxLyricsOffsetMs.toDouble(),
          divisions: 200,
          semanticFormatterCallback: (value) => '${value.round()} ms',
          onChanged: (value) => controller.set(trackId, value.round()),
        ),
        Row(
          children: [
            step('−1s', -1000),
            const SizedBox(width: 4),
            step('−250ms', -250),
            const SizedBox(width: 4),
            step('+250ms', 250),
            const SizedBox(width: 4),
            step('+1s', 1000),
          ],
        ),
      ],
    );
  }
}
