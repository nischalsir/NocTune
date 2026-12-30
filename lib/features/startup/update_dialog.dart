// The Glass window is as in Mornye (lib/widgets/update_dialog.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE and COPYING. Changed for NocTune: its
// own window and buttons, and the download goes on when it is closed.

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_look.dart';
import '../../core/theme/noc_palette.dart';
import '../../core/tr.dart';
import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import '../../third_party/mornye/material/release_notes.dart';
import '../../third_party/mornye/material/update_sheet.dart';
import '../../third_party/mornye/update_download.dart';
import '../../third_party/spotiflac/mornye_theme.dart';
import 'update_service.dart';

/// What the user chose in the update popup. [updateNow] is under way already.
enum UpdateChoice { updateNow, later, dontRemind }

/// Opens the page of [release], where there is nothing to install here.
Future<bool> openReleasePage(ReleaseInfo release) async {
  try {
    return await launchUrl(release.url, mode: LaunchMode.externalApplication);
  } on Exception {
    return false;
  }
}

/// Tells the user about a newer release, downloads it and hands it to
/// Android's installer. An optional update can be put off or silenced; a
/// required one offers only the update, and can't be dismissed by tapping
/// outside or pressing back. [startNow] begins at once.
Future<UpdateChoice?> showUpdateDialog(
  BuildContext context,
  UpdatePrompt prompt, {
  bool startNow = false,
}) async {
  final download = UpdateDownload.instance;
  await download.find(prompt.release);
  if (!context.mounted) return null;
  final choice = context.isMaterialLook
      ? await showUpdateSheet(context, prompt, startNow: startNow)
      : _UpdateDialogState._shown
      ? null
      : await showNocDialog<UpdateChoice>(
          context,
          dismissible: !prompt.required,
          builder: (_) => UpdateDialog(prompt: prompt, startNow: startNow),
        );
  // Tapping outside while it downloads puts nothing off.
  return choice ??
      (download.phaseOf(prompt.release.version) == UpdatePhase.offer
          ? null
          : UpdateChoice.updateNow);
}

/// The window of a new version in the Glass look; the Material look has the
/// `UpdateSheet`.
class UpdateDialog extends StatefulWidget {
  const UpdateDialog({super.key, required this.prompt, this.startNow = false});

  final UpdatePrompt prompt;
  final bool startNow;

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  static bool _shown = false;

  final _download = UpdateDownload.instance;
  String? _notice;

  ReleaseInfo get _release => widget.prompt.release;
  UpdatePhase get _phase => _download.phaseOf(_release.version);

  @override
  void initState() {
    super.initState();
    _shown = true;
    _download
      ..watch()
      ..addListener(_changed);
    if (widget.startNow) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _goOn());
    }
  }

  @override
  void dispose() {
    _shown = false;
    _download
      ..removeListener(_changed)
      ..unwatch();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// Does what comes next: downloads and installs, or tries that again.
  Future<void> _goOn() async {
    if (!mounted || _phase == UpdatePhase.downloading) return;
    setState(() => _notice = null);
    if (_release.apk == null) {
      final opened = await openReleasePage(_release);
      if (!mounted) return;
      if (!opened) {
        setState(() => _notice = tr('Unable to open link. Please try again.'));
      } else if (!widget.prompt.required) {
        _close(UpdateChoice.updateNow);
      }
      return;
    }
    if (_phase != UpdatePhase.ready) await _download.start(_release);
    if (!mounted) return;
    if (_phase == UpdatePhase.failed) {
      setState(() => _notice = tr('Failed to download update'));
    } else if (_phase == UpdatePhase.ready) {
      try {
        await _download.install();
      } on Exception {
        if (!mounted) return;
        setState(
          () =>
              _notice = tr('The installation did not start. Try it once more.'),
        );
      }
    }
  }

  void _close(UpdateChoice choice) => Navigator.of(context).pop(choice);

  @override
  Widget build(BuildContext context) {
    final palette = context.noc;
    final text = Theme.of(context).textTheme;
    final required = widget.prompt.required;
    final downloading = _phase == UpdatePhase.downloading;
    final notice = _notice;
    return NocDialogCard(
      icon: CupertinoIcons.square_arrow_down_fill,
      title: required ? tr('Update required') : tr('Update available'),
      actions: [
        if (downloading) ...[
          if (!required)
            PillButton(
              label: tr('Run in Background'),
              onTap: () => _close(UpdateChoice.updateNow),
            ),
          PillButton(label: tr('Cancel'), onTap: _download.stop),
        ] else ...[
          PillButton(
            icon: _release.apk == null
                ? CupertinoIcons.arrow_up_right_square
                : CupertinoIcons.arrow_down_to_line,
            label: _release.apk == null
                ? tr('View Release')
                : _phase == UpdatePhase.ready
                ? tr('Install')
                : tr('Download & Install'),
            filled: true,
            onTap: _goOn,
          ),
          if (!required) ...[
            PillButton(
              label: tr('Later'),
              onTap: () => _close(UpdateChoice.later),
            ),
            PillButton(
              label: tr("Don't remind me about this version"),
              onTap: () => _close(UpdateChoice.dontRemind),
            ),
          ],
        ],
      ],
      children: [
        Text(
          required
              ? tr(
                  'This version of NocTune is no longer supported. Update '
                  'to keep using the app.',
                )
              : tr('A newer version of NocTune is ready.'),
          style: text.bodyLarge,
        ),
        const SizedBox(height: 16),
        _Well(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: _Version(
                  label: tr('INSTALLED'),
                  version: widget.prompt.installed.label,
                  color: palette.textSecondary,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  size: 20,
                  color: palette.accent,
                ),
              ),
              Flexible(
                child: _Version(
                  label: tr('LATEST'),
                  version: _release.version.label,
                  color: palette.accent,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (downloading)
          _Well(child: _Progress(download: _download))
        else ...[
          Text(tr("WHAT'S NEW"), style: text.titleSmall),
          const SizedBox(height: 8),
          _Well(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 156),
              child: SingleChildScrollView(
                child: SizedBox(
                  width: double.infinity,
                  child: Text(_notes(), style: text.bodyMedium),
                ),
              ),
            ),
          ),
        ],
        if (notice != null) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(
              notice,
              style: text.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        ],
      ],
    );
  }

  String _notes() {
    final lines = <String>[];
    for (final section in ReleaseNotes.parse(_release.text).sections) {
      if (lines.isNotEmpty) lines.add('');
      if (section.title case final title?) lines.add(title);
      for (final change in section.changes) {
        lines.add(
          '•  ${change.title}${change.text.isEmpty ? '' : ': ${change.text}'}',
        );
      }
    }
    return lines.isEmpty
        ? tr('See the release notes for details.')
        : lines.join('\n');
  }
}

/// The soft box the parts of the window lie in.
class _Well extends StatelessWidget {
  const _Well({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    decoration: BoxDecoration(
      color: MornyeTheme.controlFill(context),
      borderRadius: BorderRadius.circular(16),
    ),
    child: child,
  );
}

class _Progress extends StatelessWidget {
  const _Progress({required this.download});

  final UpdateDownload download;

  static const _megabyte = 1024 * 1024;

  @override
  Widget build(BuildContext context) {
    final palette = context.noc;
    final text = Theme.of(context).textTheme;
    final share = download.share;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('Downloading…'), style: text.titleSmall),
        const SizedBox(height: 12),
        LinearProgressIndicator(
          value: share,
          minHeight: 6,
          color: palette.accent,
          backgroundColor: MornyeTheme.controlFill(context),
          borderRadius: BorderRadius.circular(4),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                download.total > 0
                    ? tr('{received} of {total} MB', {
                        'received': download.received ~/ _megabyte,
                        'total': (download.total / _megabyte).round(),
                      })
                    : tr('Starting download...'),
                style: text.bodySmall,
              ),
            ),
            if (share != null)
              Text(
                '${(share * 100).toInt()}%',
                style: text.bodySmall?.copyWith(
                  color: palette.accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _Version extends StatelessWidget {
  const _Version({
    required this.label,
    required this.version,
    required this.color,
  });

  final String label;
  final String version;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      children: [
        Text(label, style: text.labelSmall),
        const SizedBox(height: 4),
        Text(version, style: text.titleMedium?.copyWith(color: color)),
      ],
    );
  }
}
