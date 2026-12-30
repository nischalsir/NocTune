// The list of pages and its search, as Mornye's glass style draws them
// (lib/screens/settings/settings_tab.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's pages.

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tr.dart';
import '../../third_party/mornye/frame_boost.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../home/recommended_page.dart';
import '../profile/profile_card.dart';
import '../startup/startup_prompts.dart';
import 'settings_catalog.dart';
import 'settings_page_frame.dart';

/// Settings, opened from the profile picture on Home: the listener, a search
/// over every setting, and the pages they are on.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _open(SettingsDestination destination, [String? setting]) {
    FocusManager.instance.primaryFocus?.unfocus();
    final page = destination.page();
    openSettingsPage(
      context,
      setting == null
          ? page
          : SettingsSearchHighlightScope(targetLabel: setting, child: page),
    );
  }

  Widget _row(SettingsDestination destination, [String? setting]) =>
      SettingsItem(
        key: ValueKey('settings:${destination.title}:${setting ?? ''}'),
        icon: destination.icon,
        iconColor: destination
            .color[Theme.of(context).brightness == Brightness.dark ? 300 : 800],
        title: setting ?? destination.title,
        subtitle: setting == null ? null : destination.title,
        onTap: () => _open(destination, setting),
      );

  @override
  Widget build(BuildContext context) {
    final catalog = settingsCatalog(
      android: defaultTargetPlatform == TargetPlatform.android,
      updates: ref.watch(updateServiceProvider).value?.isConfigured ?? false,
      recommendations: ref.watch(hasRecommendationsProvider),
      performance: ref.watch(frameBoostSupportedProvider),
    );
    final query = _query.text.trim();
    final found = searchSettings(catalog, query);
    const margin = EdgeInsets.fromLTRB(16, 12, 16, 12);
    return SettingsPageFrame(
      title: tr('Settings'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: SettingsSearchField(
            controller: _query,
            hint: tr('Search settings'),
            onChanged: (_) => setState(() {}),
          ),
        ),
        if (query.isEmpty) ...[
          const Padding(padding: margin, child: ProfileCard()),
          for (final group in catalog)
            SettingsGroup(
              margin: margin,
              dividerIndent: 52,
              children: [for (final page in group) _row(page)],
            ),
        ] else if (found.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 48, 32, 32),
            child: Text(
              tr('No settings match “{query}”', {'query': query}),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          )
        else
          SettingsGroup(
            margin: margin,
            dividerIndent: 52,
            children: [
              for (final (:page, :setting) in found) _row(page, setting),
            ],
          ),
      ],
    );
  }
}
