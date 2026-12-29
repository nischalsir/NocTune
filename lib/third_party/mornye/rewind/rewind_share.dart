// From Mornye (lib/screens/listening_rewind/rewind_share.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in the folder above. Changed for NocTune:
// only the phone sheet, with its glass look.

import 'dart:io' show File;
import 'dart:ui' show ImageByteFormat;
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, SharePlus, XFile;

import '../action_button.dart';
import 'rewind_words.dart';
import 'rewind_page.dart';
import 'rewind_history.dart';

/// The card's layout size. Its image is three times this: the 1080 x 1920
/// story format.
const rewindShareCardSize = Size(360, 640);
const _pixelRatio = 3.0;

/// A period's number, listening time, top artists and top songs on one
/// image. Its layout ignores the device, so every phone and computer makes
/// the same card.
class RewindShareCard extends StatefulWidget {
  const RewindShareCard({
    super.key,
    required this.rewind,
    required this.period,
  });

  final ListeningRewind rewind;
  final ListeningRewindPeriod period;

  @override
  State<RewindShareCard> createState() => _RewindShareCardState();
}

class _RewindShareCardState extends State<RewindShareCard> {
  final _stage = RewindStage(RewindCovers())..still = true;
  late RewindTale _tale;
  late final _look = RewindLook.of(widget.period);
  late final _number = RewindNumber(
    RewindLook.digitsOf(widget.period, widget.rewind.range.lastDay),
    {for (final total in widget.rewind.summary.tracks) ?total.track.artwork}
        .take(16)
        .toList(),
  );

  /// Everything starts on this line, in the panels and outside them.
  static const _edge = 28.0;
  static const _heading = 40.0;
  static const _rowHeight = 38.0;

  /// The room under the panels, with the app's name in the middle of it.
  static const _footer = 56.0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = Theme.of(context).textTheme;
    _stage
      ..rtl = Directionality.of(context) == TextDirection.rtl
      ..size = rewindShareCardSize
      ..setFonts(theme.displayLarge!, theme.bodyLarge!)
      ..clearTexts();
    _tale = RewindTale(
      stage: _stage,
      rewind: widget.rewind,
      period: widget.period,
      l10n: rewindTexts,
      locale: RewindTexts.locale,
    );
  }

  @override
  void dispose() {
    _stage.dispose();
    _stage.covers.dispose();
    super.dispose();
  }

  String get _title => widget.period == ListeningRewindPeriod.year
      ? rewindTexts.listeningRewindYearTitle(
          '${widget.rewind.range.start.year}',
        )
      : rewindTexts.listeningRewindIntroTitle;

  void _paint(Canvas canvas, Size size) {
    final brush = RewindBrush(canvas, _stage);
    final l10n = rewindTexts;
    final rewind = widget.rewind;
    final ink = _look.ink;
    final Size(:width) = size;
    double start(double x) => _stage.flip(x);
    canvas.drawRect(Offset.zero & size, Paint()..color = _look.color);
    brush.text(
      _title,
      Offset(start(_edge), 29),
      size: 16,
      least: 12,
      maxWidth: width - _edge * 2,
      color: ink,
      weight: FontWeight.w700,
      tracking: -.02,
    );

    final minutes = _tale.number(rewind.minutes);
    final unit = l10n.listeningRewindMinutesUnit(rewind.minutes);
    final digits = _number.digits;
    final empty = Color.lerp(_look.color, ink, .3)!;
    if (digits.length > 1) {
      final large = (width - _edge * 2 + 6) / (.62 * digits.length);
      for (final (i, digit) in digits.indexed) {
        // Digits read left to right in every language.
        digit.paint(
          brush,
          Offset(_edge - 3 + (i + .5) * large * .62, 99),
          large,
          page: _look.color,
          empty: empty,
        );
      }
      final wide = _stage.text(
        unit,
        size: 19,
        color: ink,
        weight: FontWeight.w700,
        tracking: -.02,
        maxWidth: width * .4,
      );
      final fit = _stage.fit(
        minutes,
        size: 42,
        least: 20,
        width: width - _edge * 2 - wide.width - 10,
        weight: FontWeight.w900,
        tracking: -.045,
      );
      final number = _stage.text(
        minutes,
        size: fit,
        color: ink,
        weight: FontWeight.w900,
        tracking: -.045,
      );
      brush
        ..text(
          minutes,
          Offset(start(_edge), 186),
          size: fit,
          color: ink,
          weight: FontWeight.w900,
          tracking: -.045,
          onBaseline: true,
        )
        ..text(
          unit,
          Offset(start(_edge + number.width + 8), 186),
          size: 19,
          maxWidth: width * .4,
          color: ink,
          weight: FontWeight.w700,
          tracking: -.02,
          onBaseline: true,
        );
    } else {
      const large = 164.0;
      digits.single.paint(
        brush,
        Offset(start(_edge + large * .3), 117),
        large,
        page: _look.color,
        empty: empty,
      );
      const from = _edge + large * .62 + 14;
      final room = width - from - _edge;
      final fit = _stage.fit(
        minutes,
        size: 60,
        least: 22,
        width: room,
        weight: FontWeight.w900,
        tracking: -.05,
      );
      brush
        ..text(
          periodWord(l10n, widget.period),
          Offset(start(from), 80),
          size: 19,
          least: 13,
          maxWidth: room,
          color: ink,
          weight: FontWeight.w700,
          tracking: -.02,
        )
        ..text(
          minutes,
          Offset(start(from), 147),
          size: fit,
          color: ink,
          weight: FontWeight.w900,
          tracking: -.05,
          onBaseline: true,
        )
        ..text(
          unit,
          Offset(start(from), 172),
          size: 19,
          maxWidth: room,
          color: ink,
          weight: FontWeight.w700,
          tracking: -.02,
          onBaseline: true,
        );
    }

    final light = Color.lerp(_look.color, const Color(0xFFFFFFFF), .72)!;
    var top = 203.0;
    void panel(String heading, double height, void Function(double top) paint) {
      brush
        ..box(Rect.fromLTWH(12, top, width - 24, height), 24, ink)
        ..text(
          heading,
          Offset(start(_edge), top + 24),
          size: 14,
          maxWidth: width - _edge * 2,
          color: _look.color,
          weight: FontWeight.w700,
        );
      paint(top + _heading);
      top += height + 8;
    }

    void rank(int place, Offset at) => brush.text(
      '$place',
      at,
      size: 13,
      color: _look.color,
      weight: FontWeight.w800,
      anchor: .5,
    );

    final artists = rewind.topArtists.take(3).toList();
    if (artists.isNotEmpty) {
      panel(l10n.listeningStatsTopArtists, 134, (top) {
        const column = (360 - _edge * 2) / 3;
        // The longest name sets the size of all three.
        final size = [
          for (final MapEntry(key: name) in artists)
            _stage.fit(
              name,
              size: 13,
              least: 11,
              width: column - 8,
              weight: FontWeight.w700,
              tracking: -.015,
            ),
        ].reduce(math.min);
        for (final (i, MapEntry(key: name)) in artists.indexed) {
          final x = start(_edge + (i + .5) * column);
          final radius = 31.0 - i * 3;
          final middle = Offset(x, top + 34);
          brush.shaped(
            _tale.coverOf(name),
            _tale.shapeOf(name),
            middle,
            radius,
            empty: empty,
          );
          rank(i + 1, middle - Offset(_stage.rtl ? -40 : 40, 0));
          brush.text(
            name,
            Offset(x, top + 77),
            size: size,
            maxWidth: column - 8,
            color: light,
            weight: FontWeight.w700,
            tracking: -.015,
            anchor: .5,
          );
        }
      });
    }

    final songs = rewind.summary.tracks.take(5).toList();
    if (songs.isEmpty) return;
    panel(
      l10n.listeningStatsTopTracks,
      _heading + songs.length * _rowHeight + 10,
      (top) {
        const cover = 30.0;
        const from = _edge + 66;
        for (final (i, total) in songs.indexed) {
          final y = top + (i + .5) * _rowHeight;
          rank(i + 1, Offset(start(_edge + 5), y));
          brush
            ..square(
              total.track.artwork,
              Offset(start(_edge + 24 + cover / 2), y),
              cover,
              empty: empty,
              corner: 7,
            )
            ..text(
              total.track.title,
              Offset(start(from), y - 7),
              size: 13.5,
              maxWidth: width - from - _edge,
              color: light,
              weight: FontWeight.w700,
              tracking: -.015,
            )
            ..text(
              total.track.artist,
              Offset(start(from), y + 8.5),
              size: 11,
              maxWidth: width - from - _edge,
              color: light.withValues(alpha: .74),
              weight: FontWeight.w500,
            );
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = rewindTexts;
    return SizedBox.fromSize(
      size: rewindShareCardSize,
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(
          devicePixelRatio: _pixelRatio,
          textScaler: TextScaler.noScaling,
        ),
        child: Semantics(
          image: true,
          label:
              '$_title. ${_tale.number(widget.rewind.minutes)} '
              '${l10n.listeningRewindMinutesUnit(widget.rewind.minutes)}',
          child: CustomPaint(
            painter: RewindPainter(_stage, _paint),
            child: Align(
              alignment: AlignmentDirectional.bottomStart,
              child: Container(
                height: _footer,
                padding: const EdgeInsetsDirectional.only(start: _edge),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.appName,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: _look.ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What the number of [period] counts: weeks, months or this year.
String periodWord(RewindTexts l10n, ListeningRewindPeriod period) =>
    switch (period) {
      ListeningRewindPeriod.weeks => l10n.listeningRewindWeeksWord(4),
      ListeningRewindPeriod.quarter => l10n.listeningRewindMonthsWord(3),
      ListeningRewindPeriod.halfYear => l10n.listeningRewindMonthsWord(6),
      ListeningRewindPeriod.year => l10n.listeningRewindYearWord,
    };

/// Draws the [RepaintBoundary] behind [boundaryKey] into a PNG named
/// [fileName] in the temporary folder, or null before it is laid out.
Future<File?> captureBoundaryToPngFile(
  GlobalKey boundaryKey, {
  required double pixelRatio,
  required String fileName,
}) async {
  final boundary =
      boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
  if (boundary == null) return null;
  final image = await boundary.toImage(pixelRatio: pixelRatio);
  final bytes = await image.toByteData(format: ImageByteFormat.png);
  image.dispose();
  if (bytes == null) return null;
  final directory = await getTemporaryDirectory();
  final file = File('${directory.path}/$fileName');
  await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
  return file;
}

/// Hands a captured Rewind image to the phone's share sheet.
Future<void> shareRewindImage(
  File image, {
  required String text,
  Rect? origin,
}) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(image.path, mimeType: 'image/png')],
      text: text,
      sharePositionOrigin: origin,
    ),
  );
}

/// Previews the card and shares it. Pops with true to share the page on
/// screen instead, which the story captures itself.
class RewindShareSheet extends StatefulWidget {
  const RewindShareSheet({
    super.key,
    required this.rewind,
    required this.period,
  });

  final ListeningRewind rewind;
  final ListeningRewindPeriod period;

  @override
  State<RewindShareSheet> createState() => _RewindShareSheetState();
}

class _RewindShareSheetState extends State<RewindShareSheet> {
  final _cardKey = GlobalKey();
  final _shareButtonKey = GlobalKey();
  var _sharing = false;

  /// Shown in the sheet, since a page message would sit behind it.
  String? _notice;

  Future<void> _share() async {
    if (_sharing) return;
    final l10n = rewindTexts;
    final button = _shareButtonKey.currentContext?.findRenderObject();
    final origin = button is RenderBox && button.hasSize
        ? button.localToGlobal(Offset.zero) & button.size
        : null;
    setState(() {
      _sharing = true;
      _notice = null;
    });
    try {
      // A cover can still be waiting for paint when Share is tapped.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final file = await captureBoundaryToPngFile(
        _cardKey,
        pixelRatio: _pixelRatio,
        fileName: 'noctune_rewind_card.png',
      );
      if (file == null) throw StateError('Card could not be captured');
      await shareRewindImage(
        file,
        text: l10n.listeningRewindIntroTitle,
        origin: origin,
      );
    } catch (_) {
      if (mounted) setState(() => _notice = l10n.listeningRewindShareError);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = rewindTexts;
    final previewHeight = math.min(
      MediaQuery.sizeOf(context).height * 0.6,
      rewindShareCardSize.height,
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: previewHeight,
              width: previewHeight * rewindShareCardSize.aspectRatio,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: FittedBox(
                  child: RepaintBoundary(
                    key: _cardKey,
                    child: RewindShareCard(
                      rewind: widget.rewind,
                      period: widget.period,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (_notice case final notice?) ...[
              Semantics(
                liveRegion: true,
                child: Text(
                  notice,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: Theme.of(context).colorScheme.error),
                ),
              ),
              const SizedBox(height: 8),
            ],
            // Both as wide as the card over them, or as their longer text.
            ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: previewHeight * rewindShareCardSize.aspectRatio,
              ),
              child: IntrinsicWidth(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    MornyeActionButton(
                      key: _shareButtonKey,
                      onPressed: _sharing ? null : _share,
                      icon: CupertinoIcons.share,
                      label: l10n.listeningRewindShareCard,
                    ),
                    const SizedBox(height: 8),
                    MornyeActionButton(
                      kind: MornyeActionKind.tonal,
                      onPressed: _sharing
                          ? null
                          : () => Navigator.of(context).pop(true),
                      icon: CupertinoIcons.photo,
                      label: l10n.listeningRewindShareSlide,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
