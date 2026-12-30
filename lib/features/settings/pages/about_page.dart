// The card at the top is as in Mornye (lib/screens/settings/about_page.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune.

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tr.dart';
import '../../../third_party/mornye/material/look_icon.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../startup/startup_prompts.dart';
import '../settings_actions.dart';
import '../settings_page_frame.dart';
import 'logs_page.dart';

/// The app, its maker and what it is made with.
class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  static const _copyright = '© 2026 Nischal Pandey';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(installedVersionProvider).value;
    // Its picture stands for the card, and the log has no tile of its own.
    final inPlace = SettingsPartScope.maybeOf(context) != null;
    return SettingsPageFrame(
      title: tr('About'),
      children: [
        if (!inPlace)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: _HeaderCard(version: version?.label),
          ),
        SettingsSectionHeader(tr('Developer')),
        SettingsGroup(
          children: [
            SettingsItem(
              leading: _Initial('N'),
              title: tr('Nischal Pandey'),
              subtitle: tr('Designs and builds NocTune'),
            ),
          ],
        ),
        SettingsSectionHeader(tr('Links')),
        SettingsGroup(
          dividerIndent: 52,
          children: [
            _Link(
              icon: CupertinoIcons.camera,
              title: tr('Instagram'),
              shown: '@cigsafternischal',
              url: 'https://instagram.com/cigsafternischal',
              fallback: tr('Instagram: @cigsafternischal'),
            ),
            _Link(
              icon: CupertinoIcons.mail,
              title: tr('Email'),
              shown: 'nischalpandey.dev@gmail.com',
              url: 'mailto:nischalpandey.dev@gmail.com',
            ),
            _Link(
              icon: CupertinoIcons.chevron_left_slash_chevron_right,
              title: tr('Source code'),
              shown: 'github.com/nischalsir/NocTune',
              url: 'https://github.com/nischalsir/NocTune',
            ),
            _Link(
              icon: CupertinoIcons.exclamationmark_bubble,
              title: tr('Report a problem'),
              shown: tr('Or ask for something new, on GitHub'),
              url: 'https://github.com/nischalsir/NocTune/issues',
              fallback: 'github.com/nischalsir/NocTune/issues',
            ),
          ],
        ),
        SettingsSectionHeader(tr('App')),
        SettingsGroup(
          dividerIndent: 52,
          children: [
            SettingsItem(
              icon: CupertinoIcons.info,
              title: tr('Version'),
              subtitle: version == null
                  ? tr('Reading the version…')
                  : tr('Version {version} (build {build})', {
                      'version': version.label,
                      'build': version.build,
                    }),
            ),
            if (inPlace)
              SettingsItem(
                icon: Icons.article_outlined,
                title: tr('Logs'),
                onTap: () => openSettingsPage(context, const LogsPage()),
              ),
            SettingsItem(
              icon: CupertinoIcons.doc_text,
              title: tr('Open-source licences'),
              subtitle: tr('Software and typefaces NocTune uses'),
              onTap: () => showLicensePage(
                context: context,
                applicationName: 'NocTune',
                applicationVersion: version?.toString(),
                applicationLegalese: _copyright,
              ),
            ),
          ],
        ),
        const Padding(padding: EdgeInsets.all(24), child: _Footer(_copyright)),
      ],
    );
  }
}

/// A row that leaves the app.
class _Link extends StatelessWidget {
  const _Link({
    required this.icon,
    required this.title,
    required this.shown,
    required this.url,
    this.fallback,
  });

  final IconData icon;
  final String title;
  final String shown;
  final String url;

  /// Says where it leads when nothing can open it; [shown] unless given.
  final String? fallback;

  @override
  Widget build(BuildContext context) => SettingsItem(
    icon: icon,
    title: title,
    subtitle: shown,
    trailing: LookIcon(
      CupertinoIcons.arrow_up_right,
      size: 16,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
    onTap: () => openSettingsLink(context, url, fallback: fallback ?? shown),
  );
}

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({required this.version});

  final String? version;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final version = this.version;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          Container(
            width: 84,
            height: 84,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: colors.primary,
              shape: BoxShape.circle,
            ),
            child: Image.asset(
              'assets/images/noctune_mark.png',
              color: colors.onPrimary,
              excludeFromSemantics: true,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            tr('NocTune'),
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          if (version != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: .16),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'v$version',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            tr('A private player for your music, offline and online'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _Initial extends StatelessWidget {
  const _Initial(this.letter);

  final String letter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExcludeSemantics(
      child: Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: theme.colorScheme.primary.withValues(alpha: .2),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          letter,
          textScaler: TextScaler.noScaling,
          style: theme.textTheme.titleMedium,
        ),
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    textAlign: TextAlign.center,
    style: Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
  );
}
