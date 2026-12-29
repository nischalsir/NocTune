import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

/// What [error] says, without the name of the exception around it.
String extensionError(Object error) => switch (error) {
  PlatformException(:final message?) => message,
  _ => '$error',
};

InstalledExtension? _installed(ProviderContainer container, String id) =>
    container
        .read(extensionControllerProvider)
        .extensions
        .where((extension) => extension.id == id)
        .firstOrNull;

/// Gets [extension] in its newest version, installing it if it isn't, and
/// says how that went.
Future<void> installOrUpdateExtension(
  BuildContext context,
  InstalledExtension extension,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final name = extension.displayName;
  final before = _installed(container, extension.id);
  String message;
  try {
    await container
        .read(extensionControllerProvider.notifier)
        .updateFromRegistry(id: extension.id);
    final after = _installed(container, extension.id);
    // Updating passes over a failed download, so what is installed now is
    // what tells.
    message = after == null
        ? "Couldn't install $name. Check your connection and try again."
        : before == null
        ? '$name installed'
        : after.version != before.version
        ? '$name updated to v${after.version}'
        : after.hasUpdate
        ? "Couldn't update $name. Check your connection and try again."
        : 'No newer version of $name was found';
  } on Exception catch (error) {
    message = "Couldn't get $name: ${extensionError(error)}";
  }
  if (context.mounted) showSettingsMessage(context, message);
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
    title: 'Remove Extension',
    message: [
      'Are you sure you want to remove $name? What you set for it is deleted '
          'too.',
      if (builtIn) 'You can install it again from the Extension Repo.',
    ],
    confirm: 'Remove',
  );
  if (!confirmed) return false;
  String message;
  var removed = false;
  try {
    await container
        .read(extensionControllerProvider.notifier)
        .remove(extension.id);
    removed = _installed(container, extension.id) == null;
    message = removed ? '$name removed' : "Couldn't remove $name";
  } on Exception catch (error) {
    message = "Couldn't remove $name: ${extensionError(error)}";
  }
  if (context.mounted) showSettingsMessage(context, message);
  return removed;
}
