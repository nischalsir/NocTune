// From Mornye (lib/widgets/update_sheet.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own names and imports.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/tr.dart';
import '../../../features/startup/update_dialog.dart';
import '../../../features/startup/update_service.dart';
import '../update_download.dart';
import 'catch_up_picture.dart';
import 'picture_sheet.dart';
import 'release_notes.dart';
import 'release_notes_page.dart';
import 'version_picture.dart';

/// A new version in the Material style: what it brings, its download and
/// what comes after, in one sheet. The download goes on without it.
class UpdateSheet extends StatefulWidget {
  const UpdateSheet({super.key, required this.prompt, this.startNow = false});

  final UpdatePrompt prompt;

  /// Begins at once, for a notice whose button was pressed.
  final bool startNow;

  @override
  State<UpdateSheet> createState() => _UpdateSheetState();
}

typedef _Release = ({String version, ReleaseNotes notes});

class _UpdateSheetState extends State<UpdateSheet> {
  /// The one on screen, which the buttons of a notice reach.
  static _UpdateSheetState? _shown;

  final _download = UpdateDownload.instance;
  late final _resumes = _phase != UpdatePhase.offer;
  late final List<_Release> _releases = _readReleases();

  /// Those that say what they change.
  late final _told = [
    for (final release in _releases)
      if (release.notes.count > 0) release,
  ];

  /// The page with the changes, by the tab it opens on.
  int? _page;
  String? _notice;
  bool _installing = false;
  bool _watching = true;

  ReleaseInfo get _info => widget.prompt.release;
  String get _installed => widget.prompt.installed.label;

  /// The version in use is too old, so only the update leads on.
  bool get _forced => widget.prompt.required;
  UpdatePhase get _phase => _download.phaseOf(_info.version);

  // A dismissed sheet can still be mounted while its successor opens.
  bool get _inFront =>
      _shown == this &&
      _page == null &&
      ModalRoute.of(context)?.isCurrent != false;

  bool get _opensReleasePage => _info.apk == null;

  @override
  void initState() {
    super.initState();
    _shown = this;
    _download
      ..watch()
      ..addListener(_changed);
    if (widget.startNow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _goOn();
      });
    }
  }

  @override
  void dispose() {
    _stopWatching();
    super.dispose();
  }

  // A download can end while the sheet is on its way out. Its notice
  // must be free to appear as soon as the pop succeeds.
  void _stopWatching() {
    if (!_watching) return;
    _watching = false;
    _download
      ..removeListener(_changed)
      ..unwatch();
    if (_shown == this) _shown = null;
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// The new one, and before it those that were missed when it has to be
  /// taken. A preview is not among them.
  List<_Release> _readReleases() => [
    (version: _info.version.label, notes: ReleaseNotes.parse(_info.text)),
    if (_forced)
      for (final release in widget.prompt.missed)
        if (release.version != _info.version)
          (
            version: release.version.label,
            notes: ReleaseNotes.parse(release.text),
          ),
  ];

  /// Does what comes next: downloads, tries again, or installs.
  void _goOn() {
    switch (_phase) {
      case UpdatePhase.downloading:
        break;
      case UpdatePhase.ready:
        unawaited(_install());
      case UpdatePhase.offer || UpdatePhase.failed:
        _begin();
    }
  }

  void _begin() {
    if (_shown != this) return;
    setState(() {
      _notice = null;
      _page = null;
    });
    unawaited(_opensReleasePage ? _openReleasePage() : _download.start(_info));
  }

  Future<void> _openReleasePage() async {
    final opened = await openReleasePage(_info);
    if (!mounted || !_inFront) return;
    if (!opened) {
      setState(() => _notice = tr('Unable to open link. Please try again.'));
    } else if (!_forced) {
      _close(UpdateChoice.updateNow);
    }
  }

  Future<void> _install() async {
    if (_installing || _shown != this) return;
    setState(() {
      _installing = true;
      _notice = null;
    });
    try {
      await _download.install();
    } catch (_) {
      if (mounted)
        _notice = tr('The installation did not start. Try it once more.');
    }
    if (mounted) setState(() => _installing = false);
  }

  void _skip() {
    _close(UpdateChoice.dontRemind);
  }

  void _close(UpdateChoice choice) {
    if (_inFront) Navigator.of(context).pop(choice);
  }

  void _show(int tab) => setState(() => _page = tab);

  static int _megabytes(int bytes) => bytes ~/ (1024 * 1024);

  static String _left(Duration left) {
    final seconds = left.inSeconds;
    if (seconds >= 55)
      return tr(
        '{count, plural, =1{about 1 minute left} other{about {count} minutes left}}',
        {'count': (seconds / 60).round()},
      );
    if (seconds < 10) return tr('a few seconds left');
    return tr('{count, plural, other{about {count} seconds left}}', {
      'count': (seconds / 5).round() * 5,
    });
  }

  String _progressText() {
    if (_download.total <= 0) return tr('Starting download...');
    final received = _megabytes(_download.received);
    final total = math.max(received, (_download.total / (1024 * 1024)).round());
    final left = _download.left;
    return left == null
        ? tr('{received} of {total} MB', {'received': received, 'total': total})
        : tr('{received} of {total} MB, {left}', {
            'received': received,
            'total': total,
            'left': _left(left),
          });
  }

  SheetWords _words() {
    final forced = _forced;
    final later = SheetAction.quiet(
      tr('Later'),
      () => _close(UpdateChoice.later),
    );
    switch (_phase) {
      case UpdatePhase.downloading:
        return SheetWords(
          id: 'downloading',
          title: tr('Downloading {version}', {'version': _info.version.label}),
          text: _progressText(),
          actions: [
            if (!forced)
              SheetAction(
                tr('Run in Background'),
                () => _close(UpdateChoice.updateNow),
                tone: SheetActionTone.tonal,
              ),
            SheetAction.quiet(tr('Cancel'), _download.stop),
          ],
        );
      case UpdatePhase.failed:
        final kept = _megabytes(_download.kept);
        return SheetWords(
          id: 'failed',
          title: tr('The download stopped'),
          text: kept > 0 && _download.total > 0
              ? tr(
                  'It did not get through. {received} of {total} MB are already here, and the next try goes on from there.',
                  {
                    'received': kept,
                    'total': math.max(
                      kept,
                      (_download.total / (1024 * 1024)).round(),
                    ),
                  },
                )
              : tr(
                  'It did not get through. The next try starts from the beginning.',
                ),
          actions: [SheetAction(tr('Try again'), _begin), if (!forced) later],
        );
      case UpdatePhase.ready:
        return SheetWords(
          id: 'ready',
          title: tr('Ready to install'),
          text: tr(
            'Android asks you once more. Your songs, playlists and settings stay as they are.',
          ),
          notice: _notice,
          actions: [
            SheetAction(tr('Install'), _install, busy: _installing),
            if (!forced) later,
          ],
        );
      case UpdatePhase.offer:
        final size = _info.apk?.size;
        return SheetWords(
          id: 'offer',
          title: forced
              ? tr('Time to catch up')
              : tr('NocTune {version} is here', {
                  'version': _info.version.label,
                }),
          text: forced
              ? widget.prompt.missed.isEmpty
                    ? tr(
                        'This version of NocTune is no longer supported. Update to keep using the app.',
                      )
                    : tr(
                        '{count, plural, other{NocTune {current} is no longer supported. One update takes you past {count} releases, and your songs and playlists stay as they are.}}',
                        {
                          'current': _installed,
                          'count': widget.prompt.missed.length,
                        },
                      )
              : size == null
              ? tr('You have {current}.', {'current': _installed})
              : tr('You have {current}. The download is {size} MB.', {
                  'current': _installed,
                  'size': math.max(1, (size / (1024 * 1024)).round()),
                }),
          notice: _notice,
          body: _news(),
          bodyId: 'news',
          actions: [
            _main(),
            if (!forced) ...[
              later,
              SheetAction.quiet(tr('Skip this version'), _skip),
            ],
          ],
        );
    }
  }

  SheetAction _main() => SheetAction(
    _opensReleasePage ? tr('View Release') : tr('Download'),
    _begin,
  );

  /// The first changes, or for one that is far behind the versions between.
  Widget? _news() {
    if (_told.isEmpty) return null;
    if (_forced) {
      return SheetRows(
        rows: [
          for (final (index, release) in _told.take(3).indexed)
            SheetRow(
              title: release.notes.highlights.first.title,
              subtitle: tr(
                '{count, plural, =1{{version}, 1 change} other{{version}, {count} changes}}',
                {'version': release.version, 'count': release.notes.count},
              ),
              leads: true,
              onTap: () => _show(index),
            ),
        ],
      );
    }
    final notes = _told.first.notes;
    return SheetRows(
      rows: [
        for (final change in notes.highlights)
          SheetRow(
            title: change.title,
            note: change.lead.isEmpty ? null : change.lead,
          ),
        SheetRow(
          title: tr(
            '{count, plural, =1{See the change} other{See all {count} changes}}',
            {'count': notes.count},
          ),
          leads: true,
          accented: true,
          onTap: () => _show(0),
        ),
      ],
    );
  }

  Widget _changes(PictureSheetShape shape, int first) {
    final notes = _told.first.notes;
    final tabs = <ReleaseNotesTab>[
      if (_forced)
        for (final release in _told)
          (label: release.version, sections: release.notes.sections)
      else if (notes.sections.any((section) => section.title == null))
        (label: _info.version.label, sections: notes.sections)
      else
        for (final section in notes.sections)
          (
            label: '${section.title} ${section.changes.length}',
            sections: [section],
          ),
    ];
    return ReleaseNotesPage(
      shape: shape,
      title: _forced
          ? tr('What you have missed')
          : tr('New in {version}', {'version': _info.version.label}),
      tabs: tabs,
      first: first,
      onBack: () => setState(() => _page = null),
      action: _phase == UpdatePhase.offer ? _main() : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final shape = PictureSheetShape.of(context, large: true);
    final page = _page;
    final sheet = PictureSheet(
      shape: shape,
      large: true,
      canClose: !_forced,
      picture: _forced
          ? CatchUpPicture(
              CatchUpPicture.stonesOf(_installed, [
                for (final release in _releases) release.version,
              ]),
            )
          : VersionPicture(
              current: _installed,
              next: _info.version.label,
              resumes: _resumes,
            ),
      moment: switch (_phase) {
        UpdatePhase.offer => SheetMoment.offer,
        UpdatePhase.downloading => SheetMoment.working,
        UpdatePhase.failed => SheetMoment.failed,
        UpdatePhase.ready => SheetMoment.done,
      },
      progress: _phase == UpdatePhase.offer ? null : _download.share,
      words: _words(),
      page: page == null ? null : _changes(shape, page),
    );
    // Back leaves the page first.
    return PopScope(
      canPop: page == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _stopWatching();
        } else if (_page != null) {
          setState(() => _page = null);
        }
      },
      child: sheet,
    );
  }
}

/// Tells of a new version in the Material look. A sheet that is open already
/// goes on instead.
Future<UpdateChoice?> showUpdateSheet(
  BuildContext context,
  UpdatePrompt prompt, {
  bool startNow = false,
}) async {
  if (_UpdateSheetState._shown case final shown?) {
    if (startNow) shown._goOn();
    return null;
  }
  return showPictureSheet<UpdateChoice>(
    context: context,
    dismissible: !prompt.required,
    builder: (context) => UpdateSheet(prompt: prompt, startNow: startNow),
  );
}
