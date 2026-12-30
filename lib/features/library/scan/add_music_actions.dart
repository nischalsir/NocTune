import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tr.dart';
import '../../../core/widgets/pill_button.dart';
import 'scan_controller.dart';

/// The ways to get music into the library, offered on empty screens.
///
/// Android can scan the whole device. iOS apps can only see their own folder,
/// so there the route is importing files.
class AddMusicActions extends ConsumerWidget {
  const AddMusicActions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(scanControllerProvider.notifier);
    final busy = ref.watch(scanControllerProvider) is ScanRunning;
    final isAndroid = Theme.of(context).platform == TargetPlatform.android;

    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        if (isAndroid)
          PillButton(
            icon: CupertinoIcons.search,
            label: tr('Scan this device'),
            filled: true,
            onTap: busy ? null : controller.scan,
          ),
        PillButton(
          icon: CupertinoIcons.doc,
          label: tr('Import files'),
          filled: !isAndroid,
          onTap: busy ? null : controller.importFiles,
        ),
      ],
    );
  }
}
