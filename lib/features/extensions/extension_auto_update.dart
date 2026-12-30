// From Mornye (lib/providers/extension_auto_update_provider.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's extensions.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_log.dart';
import '../settings/settings_controller.dart';
import 'extension_controller.dart';
import 'extension_models.dart';

/// How old the last background check must be before returning to the app
/// checks again.
const extensionUpdateCheckInterval = Duration(hours: 6);

/// The extensions to update by themselves: enabled, with a newer version out
/// that wasn't tried yet ([attempted], by [extensionUpdateTarget]).
List<InstalledExtension> selectExtensionAutoUpdates(
  Iterable<InstalledExtension> installed, {
  Set<String> attempted = const {},
}) => [
  for (final extension in installed)
    if (extension.enabled &&
        extension.hasUpdate &&
        !attempted.contains(extensionUpdateTarget(extension)))
      extension,
];

String extensionUpdateTarget(InstalledExtension extension) =>
    '${extension.id}@${extension.latestVersion}';

/// Looks for newer extensions in the background and, while the setting is
/// on, installs them. The state is how many the last run installed.
class ExtensionAutoUpdater extends Notifier<int> {
  ExtensionAutoUpdater({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  DateTime? _lastCheckAt;
  Future<void>? _running;

  /// A version that failed isn't tried again until a newer one is out.
  final _attempted = <String>{};

  @override
  int build() => 0;

  /// Checks now, unless the last check is recent.
  Future<void> check() {
    final last = _lastCheckAt;
    if (_running case final running?) return running;
    if (!ref.read(settingsProvider).autoUpdateExtensions ||
        last != null &&
            _clock().difference(last) < extensionUpdateCheckInterval) {
      return Future.value();
    }
    _lastCheckAt = _clock();
    return _running = _run().whenComplete(() => _running = null);
  }

  Future<void> _run() async {
    try {
      final controller = ref.read(extensionControllerProvider.notifier);
      await controller.checkForUpdates();
      var updated = 0;
      for (final planned in _candidates()) {
        await _downloadsDone();
        if (!ref.mounted || !ref.read(settingsProvider).autoUpdateExtensions) {
          break;
        }
        // It may have been turned off or updated while downloads ran.
        final candidate = _candidates()
            .where((extension) => extension.id == planned.id)
            .firstOrNull;
        if (candidate == null) continue;
        _attempted.add(extensionUpdateTarget(candidate));
        try {
          await controller.updateFromRegistry(id: candidate.id);
          updated++;
        } on Exception catch (error) {
          AppLog.instance.warning(
            'Extensions',
            'Could not update ${candidate.displayName}: $error',
          );
        }
        if (!ref.mounted) return;
      }
      if (updated > 0 && ref.mounted) {
        AppLog.instance.info('Extensions', 'Updated $updated extensions');
        state = updated;
      }
    } on Exception catch (error) {
      AppLog.instance.warning('Extensions', 'Update check failed: $error');
    }
  }

  List<InstalledExtension> _candidates() => selectExtensionAutoUpdates(
    ref.read(extensionControllerProvider).extensions,
    attempted: _attempted,
  );

  /// Updating an extension reloads it, so it waits for downloads.
  Future<void> _downloadsDone() async {
    bool idle(ExtensionState state) => state.activeDownloadCount == 0;
    if (idle(ref.read(extensionControllerProvider))) return;
    final done = Completer<void>();
    final subscription = ref.listen(
      extensionControllerProvider.select(idle),
      (_, idle) {
        if (idle && !done.isCompleted) done.complete();
      },
    );
    await done.future;
    subscription.close();
  }
}

final extensionAutoUpdateProvider = NotifierProvider<ExtensionAutoUpdater, int>(
  ExtensionAutoUpdater.new,
);
