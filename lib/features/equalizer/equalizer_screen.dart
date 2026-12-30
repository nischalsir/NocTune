import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tr.dart';
import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import '../../third_party/mornye/glass_press.dart';
import '../../third_party/mornye/material/choice_group.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../../third_party/mornye/slider.dart';
import '../../third_party/spotiflac/mornye_chrome.dart';
import '../settings/settings_page_frame.dart';
import 'equalizer_controller.dart';
import 'equalizer_settings.dart';

/// The equaliser: a switch, ready-made and saved shapes, a slider for each
/// band the phone has, and a preamp.
class EqualizerScreen extends ConsumerWidget {
  const EqualizerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(equalizerProvider);
    final controller = ref.read(equalizerProvider.notifier);
    final on = settings.enabled;
    // The name of the shape in use, when it is one the user saved.
    final name = settings.curve.name;
    final savedName = settings.saved.any((curve) => curve.name == name)
        ? name
        : null;

    return SettingsPageFrame(
      title: tr('Equalizer'),
      children: [
        SettingsGroup(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          children: [
            SettingsSwitchItem(
              title: on ? tr('On') : tr('Off'),
              subtitle: on
                  ? tr('The sound is shaped by the settings below.')
                  : tr('Files are played as they are.'),
              value: on,
              onChanged: controller.setEnabled,
            ),
          ],
        ),
        // Switched off, the rest is shown but cannot be changed.
        IgnorePointer(
          ignoring: !on,
          child: AnimatedOpacity(
            opacity: on ? 1 : 0.5,
            duration: const Duration(milliseconds: 200),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SettingsSectionHeader(tr('Presets')),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 4, 8, 8),
                  child: AppChoiceChipGroup(
                    child: Row(
                      children: [
                        for (final curve in [
                          ...builtInCurves,
                          ...settings.saved,
                        ])
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 8),
                            child: _ShapeChip(
                              label: curve.name!,
                              selected: curve.name == settings.curve.name,
                              onTap: () => controller.choose(curve),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                SettingsGroup(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 16, 8, 16),
                      child: ref
                          .watch(equalizerBandsProvider)
                          .when(
                            data: (bands) => _Bands(
                              bands: bands,
                              levels: settings.curve.levelsFor(bands),
                              onChanged: on
                                  ? (index, db) =>
                                        controller.setBand(bands, index, db)
                                  : null,
                            ),
                            loading: () => _Note(
                              tr(
                                'Play a song first. The phone gives NocTune its '
                                'equaliser bands once a song is loaded.',
                              ),
                            ),
                            error: (_, _) => _Note(
                              tr(
                                'This device has no equaliser NocTune can use.',
                              ),
                            ),
                          ),
                    ),
                  ],
                ),
                SettingsGroup(
                  margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(child: _Label(tr('Preamp'))),
                              _Label(formatDb(settings.preampDb), quiet: true),
                            ],
                          ),
                          MornyeSlider(
                            key: const ValueKey('equalizer-preamp'),
                            value: settings.preampDb,
                            min: EqualizerSettings.minPreampDb,
                            max: EqualizerSettings.maxPreampDb,
                            divisions:
                                (EqualizerSettings.maxPreampDb -
                                        EqualizerSettings.minPreampDb)
                                    .round(),
                            semanticFormatterCallback: formatDb,
                            onChanged: on ? controller.setPreamp : null,
                          ),
                          _Small(
                            tr(
                              'Lower it if the sound distorts when it is loud '
                              'or after raising bands. Raising it makes quiet '
                              'songs louder, and can distort loud ones.',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      PillButton(
                        label: tr('Save as preset'),
                        onTap: () async {
                          final name = await _askName(context);
                          if (name != null) controller.save(name);
                        },
                      ),
                      if (savedName != null)
                        PillButton(
                          label: tr('Delete "{savedName}"', {
                            'savedName': savedName,
                          }),
                          onTap: () => controller.delete(savedName),
                        ),
                      PillButton(label: tr('Reset'), onTap: controller.reset),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Asks what to call a saved shape. Null when the user backs out.
Future<String?> _askName(BuildContext context) =>
    showNocDialog<String>(context, builder: (context) => const _NameDialog());

class _NameDialog extends StatefulWidget {
  const _NameDialog();

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// The name as typed, or null while it is blank or belongs to a
  /// ready-made shape, which keeps its name to itself.
  String? get _usable {
    final name = _name.text.trim();
    final taken = builtInCurves.any(
      (curve) => curve.name!.toLowerCase() == name.toLowerCase(),
    );
    return name.isEmpty || taken ? null : name;
  }

  void _submit() {
    final name = _usable;
    if (name != null) Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return NocDialogCard(
      title: tr('Save as preset'),
      actions: [
        ListenableBuilder(
          listenable: _name,
          builder: (context, _) => PillButton(
            label: tr('Save'),
            filled: true,
            onTap: _usable == null ? null : _submit,
          ),
        ),
        PillButton(
          label: tr('Cancel'),
          onTap: () => Navigator.of(context).pop(),
        ),
      ],
      children: [
        TextField(
          controller: _name,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: tr('Name')),
          onSubmitted: (_) => _submit(),
        ),
      ],
    );
  }
}

/// One upright slider for each band, its level above it and its pitch below.
class _Bands extends StatelessWidget {
  const _Bands({
    required this.bands,
    required this.levels,
    required this.onChanged,
  });

  final EqualizerBands bands;
  final List<double> levels;

  /// Null while the equaliser is switched off.
  final void Function(int index, double db)? onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final onChanged = this.onChanged;
    return Row(
      children: [
        for (final (index, hz) in bands.centers.indexed)
          Expanded(
            // Read out as one slider named by its pitch.
            child: MergeSemantics(
              child: Column(
                children: [
                  ExcludeSemantics(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        formatDb(levels[index]),
                        style: text.labelMedium,
                      ),
                    ),
                  ),
                  SizedBox(
                    height: 200,
                    child: MornyeSlider(
                      key: ValueKey('equalizer-band-$index'),
                      vertical: true,
                      centered: true,
                      value: levels[index],
                      min: bands.minDb,
                      max: bands.maxDb,
                      divisions: (bands.maxDb - bands.minDb).round(),
                      semanticFormatterCallback: formatDb,
                      onChanged: onChanged == null
                          ? null
                          : (db) => onChanged(index, db),
                    ),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(formatHz(hz), style: text.bodySmall),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
    child: Text(message, style: Theme.of(context).textTheme.bodyMedium),
  );
}

/// A row's words, on the page's own text styles.
class _Label extends StatelessWidget {
  const _Label(this.text, {this.quiet = false});

  final String text;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.bodyLarge?.copyWith(
        color: quiet ? theme.colorScheme.onSurfaceVariant : null,
      ),
    );
  }
}

class _Small extends StatelessWidget {
  const _Small(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
  );
}

/// A shape to pick, as a pill like the Library's sections.
class _ShapeChip extends StatelessWidget {
  const _ShapeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MornyeGlassPress(
      radius: 24,
      child: MornyeFilterChip(label: label, selected: selected, onTap: onTap),
    );
  }
}
