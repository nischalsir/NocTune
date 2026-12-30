// From Mornye (lib/screens/settings/log_screen.dart, log_screen_widgets.dart
// and lib/widgets/app_crash_banner.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: NocTune's own log,
// rows, menus and sheets, and only the phone's glass look.

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoButton, CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/app_log.dart';
import '../../../core/diagnostics.dart';
import '../../../core/tr.dart';
import '../../../third_party/mornye/action_button.dart';
import '../../../third_party/mornye/context_menu.dart';
import '../../../third_party/mornye/glass_sheet.dart';
import '../../../third_party/mornye/material/look_icon.dart';
import '../../../third_party/mornye/ordered_range_selection.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../../third_party/spotiflac/mornye_theme.dart';
import '../settings_actions.dart';
import '../settings_controller.dart';
import '../settings_page_frame.dart';

final _domainPattern = RegExp(r'domain:\s*([^\s,]+)', caseSensitive: false);
final _rateLimitPattern = RegExp(
  r'\b429\b|rate limit|too many requests',
  caseSensitive: false,
);

/// Longer messages are cut on the page; copies have all of them.
const _longestPreview = 500;

/// What happened since the app was opened, for when something goes wrong.
class LogsPage extends ConsumerStatefulWidget {
  const LogsPage({super.key});

  @override
  ConsumerState<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends ConsumerState<LogsPage> {
  final _scroll = ScrollController();
  final _search = TextEditingController();

  /// Null for every level.
  LogLevel? _level;
  bool _autoScroll = true;
  bool _selecting = false;
  final _selected = <LogEntry>{};
  LogEntry? _anchor;
  int? _updateFrame;
  int _scrollGeneration = 0;

  /// Whether the reader scrolled away from the newest row: more than
  /// [_readingFrom] of the list is below the screen.
  bool _reading = false;
  static const double _readingFrom = 24;

  @override
  void initState() {
    super.initState();
    AppLog.instance.addListener(_onLog);
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    AppLog.instance.removeListener(_onLog);
    if (_updateFrame case final frame?) {
      WidgetsBinding.instance.cancelFrameCallbackWithId(frame);
    }
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _onLog() {
    // A burst of entries is read once, before the next frame.
    _updateFrame ??= WidgetsBinding.instance.scheduleFrameCallback((_) {
      _updateFrame = null;
      if (!mounted) return;
      if (_selecting) {
        final current = AppLog.instance.entries.toSet();
        _selected.removeWhere((entry) => !current.contains(entry));
        if (_selected.isEmpty) {
          _selecting = false;
          _anchor = null;
        } else if (!_selected.contains(_anchor)) {
          _anchor = _selected.last;
        }
      }
      setState(() {});
      if (_autoScroll && !_reading && _scroll.hasClients) {
        _scrollToLatest(++_scrollGeneration);
      }
    });
  }

  void _onScroll() {
    final position = _scroll.position;
    if (position.userScrollDirection == ScrollDirection.idle) return;
    _scrollGeneration++;
    // A reader who scrolled away from the newest row is left there; the
    // page follows again once they are back at it.
    _reading = position.extentAfter > _readingFrom;
  }

  /// Turning it on takes the reader back to the newest row at once.
  void _toggleAutoScroll() {
    setState(() => _autoScroll = !_autoScroll);
    if (!_autoScroll) return;
    _reading = false;
    if (_scroll.hasClients) _scrollToLatest(++_scrollGeneration);
  }

  Future<void> _scrollToLatest(int generation) async {
    final jump = MediaQuery.disableAnimationsOf(context);
    await WidgetsBinding.instance.endOfFrame;
    while (mounted &&
        generation == _scrollGeneration &&
        _autoScroll &&
        !_reading &&
        !_selecting &&
        _scroll.hasClients) {
      final position = _scroll.position;
      if (position.extentAfter <= 0.5) return;
      if (jump) {
        position.jumpTo(position.maxScrollExtent);
      } else {
        await position.animateTo(
          position.maxScrollExtent,
          duration: const Duration(milliseconds: 100),
          curve: Curves.easeOut,
        );
      }
      // A lazy list refines its extent as new multiline rows are laid out.
      // Follow that estimate until the final row is actually visible.
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  List<LogEntry> get _shown {
    final words = _search.text.trim().toLowerCase();
    return [
      for (final entry in AppLog.instance.entries)
        if ((_level == null || entry.level == _level) &&
            (entry.tag.toLowerCase().contains(words) ||
                entry.message.toLowerCase().contains(words)))
          entry,
    ];
  }

  Future<String> _export() =>
      exportLog(performanceMode: ref.read(settingsProvider).performanceMode);

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: await _export()));
    if (mounted) showSettingsMessage(context, tr('Logs copied to clipboard'));
  }

  void _startSelecting(LogEntry entry) {
    HapticFeedback.selectionClick();
    setState(() {
      _selecting = true;
      _autoScroll = false;
      _selected.add(entry);
      _anchor = entry;
    });
  }

  void _toggle(LogEntry entry) => setState(() {
    _anchor = toggleOrderedSelection(selected: _selected, target: entry);
    if (_selected.isEmpty) _selecting = false;
  });

  void _selectRangeTo(LogEntry entry) => setState(() {
    _anchor = addOrderedSelectionRange(
      selected: _selected,
      visibleItems: _shown,
      target: entry,
      anchor: _anchor,
    );
  });

  void _stopSelecting() => setState(() {
    _selecting = false;
    _selected.clear();
    _anchor = null;
  });

  void _toggleAll() {
    final shown = _shown;
    final all = shown.isNotEmpty && shown.every(_selected.contains);
    setState(() {
      all ? _selected.removeAll(shown) : _selected.addAll(shown);
      _selecting = _selected.isNotEmpty;
      _anchor = _selected.isEmpty
          ? null
          : all
          ? _selected.last
          : shown.lastOrNull;
    });
  }

  Future<void> _copySelected() async {
    await Clipboard.setData(ClipboardData(text: logText(_selected)));
    if (!mounted) return;
    _stopSelecting();
    showSettingsMessage(context, tr('Logs copied to clipboard'));
  }

  Future<void> _share(FutureOr<String> text) async => SharePlus.instance.share(
    ShareParams(
      text: await text,
      subject: tr('{appName} logs', {'appName': tr('NocTune')}),
    ),
  );

  Future<void> _clear() async {
    final confirmed = await confirmSetting(
      context,
      title: tr('Clear Logs'),
      message: [tr('Are you sure you want to clear all logs?')],
      confirm: tr('Clear'),
    );
    if (!confirmed) return;
    if (mounted) _stopSelecting();
    AppLog.instance.clear();
  }

  Future<void> _openMenu(BuildContext button) => showMornyeContextMenu<void>(
    context: button,
    builder: (menu) {
      MornyeMenuAction action(
        IconData icon,
        String label,
        VoidCallback run, {
        bool destructive = false,
      }) => MornyeMenuAction(
        icon: icon,
        label: label,
        destructive: destructive,
        onPressed: () {
          Navigator.of(menu).pop();
          run();
        },
      );
      return MornyeContextMenu(
        groups: [
          [
            action(
              CupertinoIcons.share,
              tr('Share logs'),
              () => _share(_export()),
            ),
          ],
          [
            action(
              CupertinoIcons.trash,
              tr('Clear logs'),
              _clear,
              destructive: true,
            ),
          ],
        ],
      );
    },
  );

  Future<void> _pickLevel() async {
    // 0 is every level: a sheet that is closed gives null.
    final picked = await showSettingsChoices<int>(
      context,
      title: tr('Level'),
      selected: _level == null ? 0 : _level!.index + 1,
      choices: [
        (value: 0, icon: null, title: tr('All'), subtitle: null),
        for (final level in LogLevel.values)
          (
            value: level.index + 1,
            icon: null,
            title: level.label,
            subtitle: null,
          ),
      ],
    );
    if (picked == null || !mounted) return;
    setState(() => _level = picked == 0 ? null : LogLevel.values[picked - 1]);
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final filtered = _level != null || _search.text.trim().isNotEmpty;
    final all = shown.isNotEmpty && shown.every(_selected.contains);
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) _stopSelecting();
      },
      child: SettingsPageFrame(
        title: _selecting
            ? tr('{count} selected', {'count': _selected.length})
            : tr('Logs'),
        controller: _scroll,
        closes: _selecting,
        actions: _selecting
            ? [
                _HeaderButton(
                  all ? Icons.deselect : Icons.select_all,
                  label: all ? tr('Deselect') : tr('Select All'),
                  onTap: _toggleAll,
                ),
                _HeaderButton(
                  CupertinoIcons.doc_on_doc,
                  label: tr('Copy logs'),
                  onTap: _copySelected,
                ),
                _HeaderButton(
                  CupertinoIcons.share,
                  label: tr('Share logs'),
                  onTap: () => _share(logText(_selected)),
                ),
              ]
            : [
                _HeaderButton(
                  _autoScroll
                      ? CupertinoIcons.arrow_down_to_line
                      : CupertinoIcons.arrow_up_arrow_down,
                  label: _autoScroll
                      ? tr('Auto-scroll ON')
                      : tr('Auto-scroll OFF'),
                  onTap: _toggleAutoScroll,
                ),
                _HeaderButton(
                  CupertinoIcons.doc_on_doc,
                  label: tr('Copy logs'),
                  onTap: _copy,
                ),
                MornyeMenuReturn(
                  child: Builder(
                    builder: (button) => _HeaderButton(
                      CupertinoIcons.ellipsis,
                      label: MaterialLocalizations.of(context).showMenuTooltip,
                      onTap: () => _openMenu(button),
                    ),
                  ),
                ),
              ],
        slivers: [
          if (shown.isEmpty)
            SliverToBoxAdapter(child: _Nothing(filtered: filtered))
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              // The page's own colours are only known below its frame.
              sliver: Builder(
                builder: (context) => DecoratedSliver(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(SettingsGroup.radius),
                  ),
                  sliver: SliverList.builder(
                    itemCount: shown.length,
                    itemBuilder: (_, index) {
                      final entry = shown[index];
                      return _LogEntryTile(
                        entry: entry,
                        first: index == 0,
                        last: index == shown.length - 1,
                        selecting: _selecting,
                        selected: _selected.contains(entry),
                        onTap: () => _toggle(entry),
                        onLongPress: () => _selecting
                            ? _selectRangeTo(entry)
                            : _startSelecting(entry),
                      );
                    },
                  ),
                ),
              ),
            ),
        ],
        children: [
          const _CrashBanner(),
          SettingsSectionHeader(tr('Filter')),
          SettingsGroup(
            children: [
              _LevelRow(level: _level, onTap: _pickLevel),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                child: SettingsSearchField(
                  controller: _search,
                  hint: tr('Search logs...'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          SettingsSectionHeader(
            filtered
                ? tr('Entries ({count} filtered)', {'count': shown.length})
                : tr('Entries ({count})', {'count': shown.length}),
          ),
          _LogSummaryCard(entries: AppLog.instance.entries),
        ],
      ),
    );
  }
}

class _HeaderButton extends StatelessWidget {
  const _HeaderButton(this.icon, {required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    icon: LookIcon(icon, size: 22),
    color: Theme.of(context).colorScheme.onSurfaceVariant,
    constraints: const BoxConstraints.tightFor(width: 44, height: 44),
    padding: EdgeInsets.zero,
    onPressed: onTap,
  );
}

Color _levelColor(LogLevel level, ColorScheme colors) => switch (level) {
  LogLevel.error => colors.error,
  LogLevel.warning => colors.tertiary,
  LogLevel.info => colors.primary,
  LogLevel.detail => colors.onSurfaceVariant,
};

class _LevelRow extends StatelessWidget {
  const _LevelRow({required this.level, required this.onTap});

  final LogLevel? level;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final color = switch (level) {
      null => colors.onSurface,
      final level => _levelColor(level, colors),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        children: [
          LookIcon(
            CupertinoIcons.line_horizontal_3_decrease,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('Level'), style: theme.textTheme.bodyLarge),
                const SizedBox(height: 2),
                Text(
                  tr('Filter logs by severity'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          CupertinoButton(
            minimumSize: const Size(0, 40),
            padding: const EdgeInsetsDirectional.only(start: 16, end: 10),
            borderRadius: BorderRadius.circular(12),
            color: MornyeTheme.controlFill(context),
            onPressed: onTap,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [
                Text(
                  level?.label ?? tr('All'),
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                LookIcon(Icons.arrow_drop_down, size: 20, color: color),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LogEntryTile extends StatelessWidget {
  const _LogEntryTile({
    required this.entry,
    required this.first,
    required this.last,
    required this.selecting,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final LogEntry entry;
  final bool first, last;
  final bool selecting, selected;
  final VoidCallback onTap, onLongPress;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isError = entry.level == LogLevel.error;
    final color = _levelColor(entry.level, colors);
    const round = Radius.circular(SettingsGroup.radius);
    final shape = BorderRadius.vertical(
      top: first ? round : Radius.zero,
      bottom: last ? round : Radius.zero,
    );
    final message = entry.message.length > _longestPreview
        ? '${entry.message.substring(0, _longestPreview)}...[truncated]'
        : entry.message;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          container: true,
          selected: selected,
          onTap: selecting ? onTap : null,
          onLongPress: onLongPress,
          child: GestureDetector(
            excludeFromSemantics: true,
            behavior: HitTestBehavior.opaque,
            onTap: selecting ? onTap : null,
            onLongPress: onLongPress,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: shape,
                color: selected
                    ? colors.primaryContainer.withValues(alpha: 0.5)
                    : isError
                    ? colors.errorContainer.withValues(alpha: 0.2)
                    : null,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        logTime(entry),
                        style: TextStyle(
                          fontSize: 11,
                          fontFamily: 'monospace',
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          entry.level.label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: color,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          entry.tag,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: colors.primary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (selecting) ...[
                        const SizedBox(width: 8),
                        LookIcon(
                          selected
                              ? CupertinoIcons.check_mark_circled_solid
                              : CupertinoIcons.circle,
                          size: 20,
                          color: selected
                              ? colors.primary
                              : colors.onSurfaceVariant,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    message,
                    style: TextStyle(
                      fontSize: 13,
                      fontFamily: 'monospace',
                      color: colors.onSurface,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (!last)
          Divider(
            height: 1,
            thickness: .5,
            indent: 20,
            endIndent: 20,
            color: colors.outlineVariant,
          ),
      ],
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
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
          child: Column(
            children: [
              LookIcon(
                CupertinoIcons.doc_text,
                size: 48,
                color: quiet.withValues(alpha: .5),
              ),
              const SizedBox(height: 16),
              Text(
                filtered
                    ? tr('No entries match this filter')
                    : tr('No logs yet'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(color: quiet),
              ),
              if (!filtered) ...[
                const SizedBox(height: 4),
                Text(
                  tr('Logs will appear here as you use the app'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: quiet.withValues(alpha: .7),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The kinds of trouble the log tells of, and what to try.
class _LogSummaryCard extends StatelessWidget {
  const _LogSummaryCard({required this.entries});

  final List<LogEntry> entries;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    var errors = 0;
    var blocked = false;
    var limited = false;
    var network = false;
    var missing = false;
    final domains = <String>{};
    for (final entry in entries) {
      if (entry.level == LogLevel.error) errors++;
      final text = entry.message.toLowerCase();
      if (text.contains('isp blocking') ||
          text.contains('isp may be') ||
          text.contains('blocked by isp') ||
          text.contains('connection reset') ||
          text.contains('connection refused')) {
        blocked = true;
        if (_domainPattern.firstMatch(text)?.group(1) case final domain?) {
          domains.add(domain);
        }
      }
      limited |= _rateLimitPattern.hasMatch(text);
      network |=
          text.contains('connection') ||
          text.contains('timeout') ||
          text.contains('network') ||
          text.contains('dial');
      missing |=
          text.contains('not found') ||
          text.contains('no results') ||
          text.contains('could not find');
    }
    if (errors == 0 && !blocked && !limited && !network && !missing) {
      return const SizedBox.shrink();
    }

    final issues = [
      if (blocked)
        _IssueBadge(
          icon: Icons.block,
          label: tr('ISP BLOCKING DETECTED'),
          description: tr(
            'Your ISP may be blocking access to download services',
          ),
          suggestion: tr('Try using a VPN or change DNS to 1.1.1.1 or 8.8.8.8'),
          color: colors.error,
          domains: domains,
        ),
      if (limited)
        _IssueBadge(
          icon: CupertinoIcons.speedometer,
          label: tr('RATE LIMITED'),
          description: tr('Too many requests to the service'),
          suggestion: tr('Wait a few minutes before trying again'),
          color: colors.tertiary,
        ),
      if (network && !blocked)
        _IssueBadge(
          icon: CupertinoIcons.wifi_slash,
          label: tr('NETWORK ERROR'),
          description: tr('Connection issues detected'),
          suggestion: tr('Check your internet connection'),
          color: colors.tertiary,
        ),
      if (missing)
        _IssueBadge(
          icon: Icons.search_off,
          label: tr('TRACK NOT FOUND'),
          description: tr(
            'Some tracks could not be found on download services',
          ),
          suggestion: tr('The track may not be available in lossless quality'),
          color: colors.onSurfaceVariant,
        ),
    ];
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: (blocked ? colors.errorContainer : colors.tertiaryContainer)
            .withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              LookIcon(
                blocked ? Icons.block : CupertinoIcons.exclamationmark_triangle,
                size: 20,
                color: blocked ? colors.error : colors.tertiary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr('Issue Summary'),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: colors.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final (index, issue) in issues.indexed)
            Padding(
              padding: EdgeInsets.only(top: index == 0 ? 0 : 8),
              child: issue,
            ),
          const SizedBox(height: 12),
          Text(
            tr('Total errors: {count}', {'count': errors}),
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _IssueBadge extends StatelessWidget {
  const _IssueBadge({
    required this.icon,
    required this.label,
    required this.description,
    required this.suggestion,
    required this.color,
    this.domains = const {},
  });

  final IconData icon;
  final String label, description, suggestion;
  final Color color;
  final Set<String> domains;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              LookIcon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            description,
            style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurface),
          ),
          if (domains.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              tr('Affected: {domains}', {'domains': domains.join(', ')}),
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontFamily: 'monospace',
                fontSize: 11,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LookIcon(CupertinoIcons.lightbulb, size: 14, color: colors.primary),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  suggestion,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.primary,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The last time the app crashed or stopped responding, with its report.
class _CrashBanner extends ConsumerWidget {
  const _CrashBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final crash = ref.watch(latestAppCrashProvider).value;
    if (crash == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final color = theme.colorScheme.onErrorContainer;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(SettingsGroup.radius),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LookIcon(CupertinoIcons.exclamationmark_circle, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  crash.isAnr
                      ? tr('The app previously stopped responding')
                      : tr('The app previously crashed'),
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: color,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  crash.isAnr
                      ? tr(
                          'A diagnostic report was saved. You can copy it and '
                          'send it to the developer to help investigate.',
                        )
                      : tr(
                          'A crash report was saved. Copy it and send it to '
                          'the developer to help investigate.',
                        ),
                  style: theme.textTheme.bodyMedium?.copyWith(color: color),
                ),
                const SizedBox(height: 8),
                Text(
                  crash.description.isEmpty ? crash.reason : crash.description,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: color),
                ),
                const SizedBox(height: 12),
                // The accent may be as red as the card.
                Theme(
                  data: theme.copyWith(
                    colorScheme: theme.colorScheme.copyWith(primary: color),
                  ),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      MornyeActionButton(
                        label: tr('Copy report for developer'),
                        icon: CupertinoIcons.doc_on_doc,
                        kind: MornyeActionKind.tonal,
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: crash.report),
                          );
                          if (context.mounted) {
                            showSettingsMessage(
                              context,
                              tr('Logs copied to clipboard'),
                            );
                          }
                        },
                      ),
                      MornyeActionButton(
                        label: tr('View error and log'),
                        kind: MornyeActionKind.glass,
                        onPressed: () => _open(context, crash),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _open(BuildContext context, AppCrashReport crash) {
    final theme = Theme.of(context);
    showMornyeGlassSheet<void>(
      context,
      builder: (_) => Theme(
        data: theme,
        child: MornyeScrollableSheet(
          builder: (context, controller) => MornyeSheetFrame(
            title: tr('View error and log'),
            child: SingleChildScrollView(
              controller: controller,
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: SelectableText(
                crash.report,
                style: TextStyle(
                  fontSize: 13,
                  fontFamily: 'monospace',
                  color: theme.colorScheme.onSurface,
                  height: 1.4,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
