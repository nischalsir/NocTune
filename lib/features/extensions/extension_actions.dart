import 'package:flutter/services.dart';
import 'package:flutter/material.dart' show SnackBarAction;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tr.dart';
import '../settings/settings_actions.dart';
import '../settings/settings_page_frame.dart';
import 'extension_controller.dart';
import 'extension_models.dart';

/// The built-in extensions that were removed and can be installed again.
List<InstalledExtension> removedBuiltIns(List<InstalledExtension> installed) {
  final ids = {for (final extension in installed) extension.id};
  return [
    for (final extension in kPreinstalledMornyeExtensions)
      if (!ids.contains(extension.id)) extension,
  ];
}

/// How Android tells of a server that can't be reached.
final _unreachable = RegExp(
  'unable to resolve host|failed to connect|connection (reset|refused|abort|'
  'closed)|network is unreachable|no route to host|unexpected end of stream|'
  r'no address associated|SocketException|\b(time|timed) ?out\b',
  caseSensitive: false,
);

/// What [error] says, without the name of the exception around it.
String extensionError(Object error) {
  final said = switch (error) {
    PlatformException(:final message?) => message,
    StateError(:final message) => message,
    _ => '$error',
  };
  return _unreachable.hasMatch(said)
      ? tr('No connection to the server. Check your internet and try again.')
      : said;
}

InstalledExtension? _installed(ProviderContainer container, String id) =>
    container
        .read(extensionControllerProvider)
        .extensions
        .where((extension) => extension.id == id)
        .firstOrNull;

/// Gets [extension] in its newest version, installing it if it isn't, and
/// says how that went.
///
/// True when it is there now in its newest version. When [quiet] only a
/// failure is worth a word; [action] goes with the word of a new one.
Future<bool> installOrUpdateExtension(
  BuildContext context,
  InstalledExtension extension, {
  bool quiet = false,
  SnackBarAction? action,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final name = extension.displayName;
  final before = _installed(container, extension.id);
  String message;
  var done = false;
  try {
    await container
        .read(extensionControllerProvider.notifier)
        .updateFromRegistry(id: extension.id);
    final after = _installed(container, extension.id);
    // Updating passes over a failed download, so what is installed now is
    // what tells.
    done = after != null && !after.hasUpdate;
    message = after == null
        ? tr("Couldn't install {name}. Check your connection and try again.", {
            'name': name,
          })
        : before == null
        ? tr('{name} installed', {'name': name})
        : after.version != before.version
        ? tr('{name} updated to v{version}', {
            'name': name,
            'version': after.version,
          })
        : after.hasUpdate
        ? tr("Couldn't update {name}. Check your connection and try again.", {
            'name': name,
          })
        : tr('No newer version of {name} was found', {'name': name});
  } on Exception catch (error) {
    message = tr("Couldn't get {name}: {extensionError}", {
      'name': name,
      'extensionError': extensionError(error),
    });
  }
  if (!context.mounted || done && quiet) return done;
  showSettingsMessage(
    context,
    message,
    action: done && before == null ? action : null,
  );
  return done;
}

/// Switches [extension] on or off, and says so if that failed.
Future<void> setExtensionEnabled(
  BuildContext context,
  InstalledExtension extension,
  bool enabled,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    await container
        .read(extensionControllerProvider.notifier)
        .setEnabled(extension.id, enabled);
  } on Exception catch (error) {
    if (!context.mounted) return;
    showSettingsMessage(
      context,
      tr("Couldn't change {displayName}: {extensionError}", {
        'displayName': extension.displayName,
        'extensionError': extensionError(error),
      }),
    );
  }
}

/// Removes [extension] once the listener agrees. True when it is gone.
Future<bool> confirmRemoveExtension(
  BuildContext context,
  InstalledExtension extension,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final name = extension.displayName;
  final builtIn = kPreinstalledMornyeExtensions.any(
    (other) => other.id == extension.id,
  );
  final confirmed = await confirmSetting(
    context,
    title: tr('Remove Extension'),
    message: [
      tr(
        'Are you sure you want to remove {name}? What you set for it is deleted '
        'too.',
        {'name': name},
      ),
      if (builtIn) tr('You can install it again from the Extension Repo.'),
    ],
    confirm: tr('Remove'),
  );
  if (!confirmed) return false;
  String message;
  var removed = false;
  try {
    await container
        .read(extensionControllerProvider.notifier)
        .remove(extension.id);
    removed = _installed(container, extension.id) == null;
    message = removed
        ? tr('{name} removed', {'name': name})
        : tr("Couldn't remove {name}", {'name': name});
  } on Exception catch (error) {
    message = tr("Couldn't remove {name}: {extensionError}", {
      'name': name,
      'extensionError': extensionError(error),
    });
  }
  if (context.mounted) showSettingsMessage(context, message);
  return removed;
}

/// `1 extension`, `4 extensions`.
String extensionCount(int count) => tr(
  '{count, plural, =1{1 extension} other{{count} extensions}}',
  {'count': count},
);
