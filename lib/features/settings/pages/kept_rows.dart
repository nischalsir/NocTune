import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/kept_options.dart';
import '../../../core/tr.dart';
import '../../../third_party/mornye/settings_rows.dart';

/// A row that says what [option] is and opens a sheet with what it can be.
class KeptChoiceItem<T extends Object> extends ConsumerWidget
    implements SettingsLabelled {
  const KeptChoiceItem({
    super.key,
    required this.option,
    required this.title,
    required this.choices,
    this.subtitle,
  });

  final KeptOption<T> option;
  @override
  final String title;
  final List<SettingsChoice<T>> choices;

  /// In place of the title of the choice.
  final String? subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(keptOptionsProvider).of(option);
    return SettingsItem(
      title: title,
      subtitle:
          subtitle ??
          choices.where((it) => it.value == value).firstOrNull?.title,
      onTap: () async {
        final chosen = await showSettingsChoices<T>(
          context,
          title: title,
          selected: value,
          choices: choices,
        );
        if (chosen != null) {
          ref.read(keptOptionsProvider.notifier).set(option, chosen);
        }
      },
    );
  }
}

/// A switch for [option].
class KeptSwitchItem extends ConsumerWidget implements SettingsLabelled {
  const KeptSwitchItem({
    super.key,
    required this.option,
    required this.title,
    this.subtitle,
  });

  final KeptOption<bool> option;
  @override
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SettingsSwitchItem(
    title: title,
    subtitle: subtitle,
    value: ref.watch(keptOptionsProvider).of(option),
    onChanged: (value) =>
        ref.read(keptOptionsProvider.notifier).set(option, value),
  );
}

/// How large a cover may be.
List<SettingsChoice<int>> coverSizeChoices() => [
  for (final size in const [0, 500, 1000, 1500, 2000])
    (
      value: size,
      icon: size == 0
          ? CupertinoIcons.photo
          : CupertinoIcons.arrow_down_right_arrow_up_left,
      title: size == 0
          ? tr('Original resolution')
          : tr('{size} × {size} px', {'size': size}),
      subtitle: null,
    ),
];
