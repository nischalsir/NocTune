import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tr.dart';
import '../extensions/extension_controller.dart';
import 'lyrics_settings.dart';

/// The open lyrics database asked besides the extensions.
const kLrcLib = 'lrclib';

/// Something that is asked for a song's lyrics.
@immutable
class LyricsProviderEntry {
  const LyricsProviderEntry(
    this.id,
    this.name, {
    this.iconPath = '',
    required this.enabled,
  });

  /// [kLrcLib], or the id of an extension.
  final String id;
  final String name;
  final String iconPath;
  final bool enabled;

  LyricsProviderEntry turned({required bool on}) =>
      LyricsProviderEntry(id, name, iconPath: iconPath, enabled: on);

  @override
  bool operator ==(Object other) =>
      other is LyricsProviderEntry &&
      other.id == id &&
      other.name == name &&
      other.iconPath == iconPath &&
      other.enabled == enabled;

  @override
  int get hashCode => Object.hash(id, name, iconPath, enabled);
}

/// The order lyrics are asked for in, as it is kept: ids from first to last,
/// with a dash before one that is passed over.
String encodeLyricsProviders(Iterable<LyricsProviderEntry> providers) => [
  for (final provider in providers)
    provider.enabled ? provider.id : '-${provider.id}',
].join(',');

/// Everything lyrics can be asked of now, in the order it is asked. An
/// extension the saved order doesn't know yet comes first, as one that was
/// just installed for its lyrics.
final lyricsProvidersInOrderProvider = Provider<List<LyricsProviderEntry>>((
  ref,
) {
  final saved = ref
      .watch(
        lyricsSettingsProvider.select(
          (settings) => settings.of(LyricsSettings.providers),
        ),
      )
      .split(',');
  final all = {
    for (final extension in ref.watch(
      extensionControllerProvider.select((state) => state.extensions),
    ))
      if (extension.enabled && extension.hasLyricsProvider)
        extension.id: LyricsProviderEntry(
          extension.id,
          extension.displayName,
          iconPath: extension.iconPath,
          enabled: true,
        ),
    kLrcLib: LyricsProviderEntry(kLrcLib, tr('LRCLIB'), enabled: true),
  };
  final ordered = [
    for (final entry in saved)
      if (all.remove(entry.startsWith('-') ? entry.substring(1) : entry)
          case final provider?)
        provider.turned(on: !entry.startsWith('-')),
  ];
  return [...all.values, ...ordered];
});
