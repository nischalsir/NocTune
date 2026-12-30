// From Mornye (lib/screens/repo/shelf/shelf_item.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's own extensions.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tr.dart';
import '../../../third_party/mornye/service_health.dart';
import '../extension_controller.dart';
import '../extension_health.dart';
import '../extension_models.dart';
import '../extension_repositories.dart';
import 'shelf_ability.dart';

/// An extension as a repository has it, for one to install or to look for a
/// newer version of.
@immutable
class ShelfOffer {
  const ShelfOffer(
    this.preview, {
    this.repository = '',
    this.tags = const [],
    this.iconUrl = '',
  });

  /// As it is before it is installed.
  final InstalledExtension preview;

  /// The name of the user's own repository that lists it; empty for a
  /// built-in one.
  final String repository;
  final List<String> tags;
  final String iconUrl;

  @override
  bool operator ==(Object other) =>
      other is ShelfOffer &&
      identical(other.preview, preview) &&
      other.repository == repository;

  @override
  int get hashCode => Object.hash(preview, repository);
}

/// One extension of the page: what a repository offers, the copy that is
/// installed, or both.
@immutable
class ShelfItem {
  ShelfItem({this.offer, this.copy, this.health, this.busy = false})
    : assert(offer != null || copy != null),
      abilities = ExtensionAbility.of(
        copy ?? offer!.preview,
        tags: offer?.tags ?? const [],
      );

  final ShelfOffer? offer;
  final InstalledExtension? copy;
  final ServiceHealth? health;

  /// Whether it installs or updates now.
  final bool busy;

  final List<ExtensionAbility> abilities;

  InstalledExtension get extension => copy ?? offer!.preview;

  String get id => extension.id;
  String get key => id.toLowerCase();

  String get name => extension.displayName.isEmpty ? id : extension.displayName;

  String get description {
    final offered = offer?.preview.description.trim() ?? '';
    return tr(offered.isNotEmpty ? offered : extension.description.trim());
  }

  bool get installed => copy != null;
  bool get enabled => copy?.enabled ?? true;

  /// One that could not start is off too, but that is not what to say.
  bool get off => installed && !enabled && !broken;

  bool get hasUpdate => copy?.hasUpdate ?? false;

  /// The version that is installed, or the one there is to install.
  String get version => extension.version;
  String get newest => hasUpdate ? copy!.latestVersion : version;

  bool get broken => copy?.status == 'error';

  /// Whether its service was asked and did not answer.
  bool get silent =>
      installed &&
      enabled &&
      !broken &&
      health?.status == ServiceStatus.offline;

  bool get troubled => broken || silent;

  bool brings(ExtensionAbility? ability) =>
      ability == null || abilities.contains(ability);

  /// What it brings, in a few words for its row.
  String get summary => abilities.isEmpty
      ? description.split('\n').first
      : abilities.map((ability) => ability.title).join(', ');

  static final _breaks = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  /// Whether every word of [query] starts a word of this extension.
  bool matches(String query) {
    final asked = query.toLowerCase().split(_breaks).where((w) => w.isNotEmpty);
    if (asked.isEmpty) return true;
    final words = [
      name,
      id,
      description,
      ...?offer?.tags,
      for (final ability in abilities) ability.title,
    ].join(' ').toLowerCase().split(_breaks);
    return asked.every((part) => words.any((word) => word.startsWith(part)));
  }

  @override
  bool operator ==(Object other) =>
      other is ShelfItem &&
      identical(other.offer, offer) &&
      identical(other.copy, copy) &&
      identical(other.health, health) &&
      other.busy == busy;

  @override
  int get hashCode => Object.hash(offer, copy, health, busy);
}

/// The extensions that install or update now.
class ShelfBusy extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  /// Counts [ids] as busy until [work] is done with each.
  Future<void> during(
    List<String> ids,
    Future<void> Function(String id) work,
  ) async {
    final waiting = [
      for (final id in ids)
        if (!state.contains(id)) id,
    ];
    state = {...state, ...waiting};
    for (final id in waiting) {
      try {
        await work(id);
      } finally {
        if (ref.mounted) state = {...state}..remove(id);
      }
    }
  }
}

final shelfBusyProvider = NotifierProvider<ShelfBusy, Set<String>>(
  ShelfBusy.new,
);

/// Everything the repositories offer and everything installed, in the order
/// of the repositories. Extensions from a file come first: only this device
/// has them.
final shelfItemsProvider = Provider<List<ShelfItem>>((ref) {
  final busy = ref.watch(shelfBusyProvider);
  final copies = ref.watch(
    extensionControllerProvider.select((state) => state.extensions),
  );
  final health = ref.watch(extensionHealthProvider);
  final waiting = {for (final copy in copies) copy.id.toLowerCase(): copy};
  final listed = [
    for (final offer in [
      for (final builtIn in kPreinstalledMornyeExtensions) ShelfOffer(builtIn),
      for (final (:extension, :repository) in ref.watch(
        offeredExtensionsProvider,
      ))
        ShelfOffer(
          extension.preview,
          repository: repository,
          tags: extension.tags,
          iconUrl: extension.iconUrl,
        ),
    ])
      () {
        final id = offer.preview.id;
        final copy = waiting.remove(id.toLowerCase());
        return ShelfItem(
          offer: offer,
          copy: copy,
          health: copy == null ? null : health[copy.id],
          busy: busy.contains(id),
        );
      }(),
  ];
  return List.unmodifiable([
    for (final copy in waiting.values)
      ShelfItem(
        copy: copy,
        health: health[copy.id],
        busy: busy.contains(copy.id),
      ),
    ...listed,
  ]);
});

/// The extension called [id], or null while nothing knows it.
final shelfItemProvider = Provider.family<ShelfItem?, String>((ref, id) {
  final key = id.toLowerCase();
  return ref
      .watch(shelfItemsProvider)
      .where((item) => item.key == key)
      .firstOrNull;
});
