// The log's rows, as Mornye draws them (lib/screens/settings/log_screen.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's own log.

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/app_log.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../home/home_shelves.dart' show HomeRoundButton;
import '../settings_actions.dart';
import '../settings_page_frame.dart';

String _two(int n) => '$n'.padLeft(2, '0');

String _time(LogEntry entry) =>
    '${_two(entry.at.hour)}:${_two(entry.at.minute)}:'
    '${_two(entry.at.second)}';

String _line(LogEntry entry) =>
    '${entry.at.year}-${_two(entry.at.month)}-${_two(entry.at.day)} '
    '${_time(entry)} ${entry.level.name.toUpperCase()} ${entry.tag}: '
    '${entry.message}';

/// What happened since the app was opened, for when something goes wrong.
class LogsPage extends StatefulWidget {
  const LogsPage({super.key});

  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  final _query = TextEditingController();

  /// Null for every level.
  LogLevel? _level;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _copy(List<LogEntry> entries) async {
    await Clipboard.setData(
      ClipboardData(text: entries.reversed.map(_line).join('\n')),
    );
    if (mounted) {
      showSettingsMessage(
        context,
        entries.length == 1 ? 'Entry copied.' : 'Logs copied.',
      );
    }
  }

  Future<void> _clear() async {
    final confirmed = await confirmSetting(
      context,
      title: 'Clear the logs?',
      message: const ['The entries on this page are gone for good.'],
      confirm: 'Clear',
    );
    if (confirmed) AppLog.instance.clear();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppLog.instance,
    builder: (context, _) {
      final all = AppLog.instance.entries;
      final words = _query.text.trim().toLowerCase();
      final shown = [
        for (final entry in all)
          if ((_level == null || entry.level == _level) &&
              '${entry.tag} ${entry.message}'.toLowerCase().contains(words))
            entry,
      ];
      final filtered = _level != null || words.isNotEmpty;
      return SettingsPageFrame(
        title: 'Logs',
        actions: [
          if (shown.isNotEmpty)
            HomeRoundButton(
              CupertinoIcons.doc_on_doc,
              label: 'Copy the logs',
              onTap: () => _copy(shown),
              blurBackdrop: true,
            ),
          if (all.isNotEmpty) ...[
            const SizedBox(width: 8),
            HomeRoundButton(
              CupertinoIcons.trash,
              label: 'Clear the logs',
              onTap: _clear,
              blurBackdrop: true,
            ),
          ],
        ],
        slivers: [
          if (shown.isEmpty)
            SliverToBoxAdapter(child: _Nothing(filtered: filtered))
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: _Entries(
                entries: shown,
                onCopy: (entry) => _copy([entry]),
              ),
            ),
        ],
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: SettingsSearchField(
              controller: _query,
              hint: 'Search logs',
              onChanged: (_) => setState(() {}),
            ),
          ),
          SettingsGroup(
            children: [
              SettingsSegmentedRow(
                title: 'Level',
                labels: [
                  'All',
                  for (final level in LogLevel.values) level.label,
                ],
                selectedIndex: _level == null ? 0 : _level!.index + 1,
                onChanged: (index) => setState(
                  () => _level = index == 0 ? null : LogLevel.values[index - 1],
                ),
              ),
            ],
          ),
          SettingsSectionHeader(
            filtered
                ? '${shown.length} of ${all.length} entries'
                : all.length == 1
                ? '1 entry'
                : '${all.length} entries',
          ),
        ],
      );
    },
  );
}

class _Entries extends StatelessWidget {
  const _Entries({required this.entries, required this.onCopy});

  final List<LogEntry> entries;
  final ValueChanged<LogEntry> onCopy;

  @override
  Widget build(BuildContext context) => DecoratedSliver(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(SettingsGroup.radius),
    ),
    sliver: SliverList.separated(
      itemCount: entries.length,
      separatorBuilder: (context, _) => Divider(
        height: 1,
        thickness: .5,
        indent: 16,
        endIndent: 16,
        color: Theme.of(context).colorScheme.outlineVariant,
      ),
      itemBuilder: (_, index) =>
          _Entry(entry: entries[index], onCopy: () => onCopy(entries[index])),
    ),
  );
}

/// One entry. A long press copies it.
class _Entry extends StatelessWidget {
  const _Entry({required this.entry, required this.onCopy});

  final LogEntry entry;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final small = theme.textTheme.bodySmall?.copyWith(fontSize: 11);
    final color = switch (entry.level) {
      LogLevel.error => colors.error,
      LogLevel.warning => const Color(0xffff9f0a),
      LogLevel.info => colors.primary,
    };
    return Semantics(
      onLongPressHint: 'copy',
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onLongPress: () {
          HapticFeedback.selectionClick();
          onCopy();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    _time(entry),
                    style: small?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: .15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      entry.level.name.toUpperCase(),
                      style: small?.copyWith(
                        color: color,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      entry.tag,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: small?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                entry.message,
                maxLines: 12,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurface,
                  fontFamily: 'monospace',
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing({required this.filtered});

  final bool filtered;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.colorScheme.onSurfaceVariant;
    return SettingsGroup(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
          child: Column(
            children: [
              Icon(
                CupertinoIcons.doc_text,
                size: 44,
                color: quiet.withValues(alpha: .5),
              ),
              const SizedBox(height: 16),
              Text(
                filtered ? 'No entries match this filter' : 'No logs yet',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(color: quiet),
              ),
              if (!filtered) ...[
                const SizedBox(height: 4),
                Text(
                  'What goes wrong while NocTune is open shows up here. It is '
                  'never sent anywhere.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(color: quiet),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
