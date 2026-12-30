// From Mornye (lib/screens/lyrics_share_screen.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// only the phone's glass look, with NocTune's lyrics, covers and mark.

import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/providers.dart';
import '../../core/theme/cover_accent.dart' show averageColor;
import '../../core/theme/mornye_text_theme.dart';
import '../../core/tr.dart';
import '../../core/widgets/noc_backdrop.dart';
import '../../data/models/track.dart';
import '../../third_party/mornye/action_button.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/material/steady_page_route.dart';
import '../../third_party/mornye/motion.dart';
import '../../third_party/mornye/text_direction.dart';
import '../../third_party/mornye/widget_capture.dart';
import '../../third_party/spotiflac/mornye_chrome.dart';
import '../home/home_shelves.dart' show HomeRoundButton;
import '../library/cover_file.dart';
import '../library/share.dart';
import '../settings/settings_controller.dart';
import '../settings/settings_page_frame.dart' show showSettingsMessage;
import 'lyrics.dart';

MotionSpec _motion(BuildContext context, MotionSpec motion) =>
    MediaQuery.disableAnimationsOf(context) ? MotionSpec.still : motion;

/// Lines a card can quote, without the breaks between them. A line that holds
/// several, as with a translation, quotes each by itself.
List<LyricsShareLine> lyricsShareLines(Lyrics lyrics) => [
  for (final line in lyrics.lines)
    for (final (index, text) in line.text.split('\n').indexed)
      if (text.trim().isNotEmpty) (text: text.trim(), background: index > 0),
];

/// The row in [lyricsShareLines] of line [index] of [lyrics]; -1 for a break
/// and before the first line.
int lyricsShareRowOf(Lyrics lyrics, int index) {
  if (index < 0 || lyrics.lines[index].text.trim().isEmpty) return -1;
  return lyricsShareLines(
    Lyrics(lyrics.lines.sublist(0, index), synced: lyrics.synced),
  ).length;
}

/// Opens the lyric card editor with the line at [row] chosen.
Future<void> openLyricsShare(
  BuildContext context, {
  required Track track,
  required Lyrics lyrics,
  int row = -1,
}) => Navigator.of(context, rootNavigator: true).push(
  SteadyPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => LyricsShareScreen(
      track: track,
      lines: lyricsShareLines(lyrics),
      initialSelection: {if (row >= 0) row},
    ),
  ),
);

/// Makes a picture of a few lines of a song to share or save.
class LyricsShareScreen extends ConsumerStatefulWidget {
  const LyricsShareScreen({
    super.key,
    required this.track,
    required this.lines,
    this.initialSelection = const {},
  });

  final Track track;
  final List<LyricsShareLine> lines;
  final Set<int> initialSelection;

  @override
  ConsumerState<LyricsShareScreen> createState() => _LyricsShareScreenState();
}

class _LyricsShareScreenState extends ConsumerState<LyricsShareScreen> {
  final _cardKey = GlobalKey();
  late final Set<int> _selected = {...widget.initialSelection};
  final _initialRow = GlobalKey();

  /// Made at the list's first layout, which gives the viewport height the
  /// preselected line is centered in.
  ScrollController? _list;
  late LyricsCardStyle _style = LyricsCardStyle.load(
    ref.read(sharedPreferencesProvider),
  );
  Color? _coverColor;

  /// The lower pane shows the style choices in place of the lines.
  bool _styling = false;
  bool _busy = false;

  /// A one-line row: 56 tall with a gap of 2 below.
  static const _rowExtent = 58.0;

  @override
  void initState() {
    super.initState();
    final cover = coverImage(widget.track.artPath);
    if (cover != null) {
      unawaited(
        averageColor(cover).then((color) {
          if (mounted) setState(() => _coverColor = color);
        }),
      );
    }
    if (widget.initialSelection.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Lines that wrap make the estimate short; the built row corrects it.
        final row = _initialRow.currentContext;
        if (!mounted || row == null) return;
        Scrollable.ensureVisible(row, alignment: 0.5);
      });
    }
  }

  @override
  void dispose() {
    _list?.dispose();
    super.dispose();
  }

  /// Centers the preselected line in a [viewport] tall list, estimating
  /// rows at one line each so it opens there without a visible jump.
  double _initialOffset(double viewport) {
    if (widget.initialSelection.isEmpty || !viewport.isFinite) return 0;
    final row = widget.initialSelection.first;
    final content = widget.lines.length * _rowExtent - 2;
    final centered = (row + 0.5) * _rowExtent - viewport / 2;
    return centered.clamp(0, (content - viewport).clamp(0, double.infinity));
  }

  void _toggle(BuildContext context, int index) {
    if (!_selected.contains(index) && _selected.length >= lyricsShareMaxLines) {
      showSettingsMessage(
        context,
        tr('You can share up to {lyricsShareMaxLines} lines', {
          'lyricsShareMaxLines': lyricsShareMaxLines,
        }),
      );
      return;
    }
    setState(() {
      if (!_selected.remove(index)) _selected.add(index);
    });
  }

  void _restyle(LyricsCardStyle style) {
    setState(() => _style = style);
    style.save(ref.read(sharedPreferencesProvider));
  }

  /// Makes the picture and hands it to [use], whose answer is said.
  Future<void> _make(
    BuildContext context,
    Future<String?> Function(Uint8List picture) use,
  ) async {
    if (_busy || _selected.isEmpty) return;
    setState(() => _busy = true);
    String? message;
    try {
      // A change can still be waiting to be painted when a button is tapped.
      await WidgetsBinding.instance.endOfFrame;
      final picture = await captureBoundaryToPng(
        _cardKey,
        pixelRatio: _style.shape.pixelRatio,
      );
      message = picture == null
          ? tr("Couldn't create the lyrics image")
          : await use(picture);
    } on Exception {
      message = tr("Couldn't create the lyrics image");
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (message != null && context.mounted) {
      showSettingsMessage(context, message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final song = songShareText(widget.track.title, widget.track.artist);
    final ready = _selected.isNotEmpty && !_busy;
    return ShareCardEditor(
      title: tr('Share lyrics'),
      trailing: _SelectionCount(count: _selected.length),
      preview: ShareCardPreview(
        cardKey: _cardKey,
        shape: _style.shape,
        child: LyricsShareCard(
          title: widget.track.title,
          artist: widget.track.artist ?? '',
          cover: widget.track.artPath,
          lines: [
            for (final index in _selected.toList()..sort()) widget.lines[index],
          ],
          background: _style.background,
          shape: _style.shape,
          textSize: _style.textSize,
          align: _style.align,
          coverColor: _coverColor,
          placeholder: tr('Select up to {lyricsShareMaxLines} lines', {
            'lyricsShareMaxLines': lyricsShareMaxLines,
          }),
        ),
      ),
      controls: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: MornyeSegmentedControl(
            labels: [tr('Lyrics'), tr('Style')],
            selectedIndex: _styling ? 1 : 0,
            onChanged: (index) => setState(() => _styling = index == 1),
          ),
        ),
        Expanded(
          flex: 4,
          // The list keeps its scroll position while the style shows.
          child: IndexedStack(
            index: _styling ? 1 : 0,
            children: [
              _lineList(),
              _StylePane(style: _style, onChanged: _restyle),
            ],
          ),
        ),
      ],
      onSave: !ready
          ? null
          : (context) => _make(
              context,
              (picture) async =>
                  await savePicture(picture, '${widget.track.title} lyrics')
                  ? tr('Lyrics card saved')
                  : null,
            ),
      onShare: !ready
          ? null
          : (context) => _make(context, (picture) async {
              await sharePicture(picture, song);
              return null;
            }),
    );
  }

  Widget _lineList() => LayoutBuilder(
    builder: (context, constraints) => ListView.builder(
      controller: _list ??= ScrollController(
        initialScrollOffset: _initialOffset(constraints.maxHeight),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: widget.lines.length,
      itemBuilder: (context, index) => _LineChoice(
        key: index == widget.initialSelection.firstOrNull ? _initialRow : null,
        line: widget.lines[index],
        selected: _selected.contains(index),
        first: index == 0,
        last: index == widget.lines.length - 1,
        onTap: () => _toggle(context, index),
      ),
    ),
  );
}

/// The page a share card is made on: its preview, what it can show, and
/// Save and Share under them.
class ShareCardEditor extends ConsumerWidget {
  const ShareCardEditor({
    super.key,
    required this.title,
    this.trailing,
    required this.preview,
    required this.controls,
    required this.onSave,
    required this.onShare,
  });

  final String title;
  final Widget? trailing;
  final Widget preview;

  /// Under the preview, which takes six parts of the height.
  final List<Widget> controls;

  /// Called with a context messages can be shown from.
  final void Function(BuildContext context)? onSave;
  final void Function(BuildContext context)? onShare;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = mornyeGlassTheme(
      Theme.of(context),
      glassClarity: ref.watch(
        settingsProvider.select((s) => s.navigationGlassClarity),
      ),
    ).copyWith(snackBarTheme: Theme.of(context).snackBarTheme);
    final onSave = this.onSave;
    final onShare = this.onShare;
    return Theme(
      data: theme,
      child: NocBackdrop(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          body: SafeArea(
            child: Builder(
              builder: (context) => Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                    child: Row(
                      spacing: 14,
                      children: [
                        HomeRoundButton(
                          CupertinoIcons.xmark,
                          label: tr('Close'),
                          onTap: () => Navigator.of(context).maybePop(),
                        ),
                        Expanded(
                          child: Text(
                            title,
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        ?trailing,
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 6,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 8,
                        horizontal: 20,
                      ),
                      child: preview,
                    ),
                  ),
                  ...controls,
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                    child: Row(
                      spacing: 10,
                      children: [
                        Expanded(
                          child: MornyeActionButton(
                            icon: CupertinoIcons.arrow_down_to_line,
                            label: tr('Save'),
                            kind: MornyeActionKind.glass,
                            onPressed: onSave == null
                                ? null
                                : () => onSave(context),
                          ),
                        ),
                        Expanded(
                          child: MornyeActionButton(
                            icon: CupertinoIcons.share,
                            label: tr('Share'),
                            onPressed: onShare == null
                                ? null
                                : () => onShare(context),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fits a card to the available space. Only the full-size card inside is
/// captured, without rounded corners or shadow.
class ShareCardPreview extends StatelessWidget {
  const ShareCardPreview({
    super.key,
    required this.cardKey,
    required this.shape,
    required this.child,
  });

  final GlobalKey cardKey;
  final LyricsCardShape shape;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(28);
    return Center(
      child: AspectRatio(
        aspectRatio: shape.size.aspectRatio,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: const [
              BoxShadow(
                color: Color(0x38000000),
                blurRadius: 24,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: FittedBox(
              child: RepaintBoundary(key: cardKey, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// The card's look: background, shape, text size and alignment.
class _StylePane extends StatelessWidget {
  const _StylePane({required this.style, required this.onChanged});

  final LyricsCardStyle style;
  final ValueChanged<LyricsCardStyle> onChanged;

  @override
  Widget build(BuildContext context) {
    final label = Theme.of(context).textTheme.titleSmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    Widget group(String title, Widget choice) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 8, bottom: 4),
            child: Text(title, style: label),
          ),
          choice,
        ],
      ),
    );
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      children: [
        group(
          'Background',
          ShareCardBackgroundPicker(
            value: style.background,
            onChanged: (value) => onChanged(style.copyWith(background: value)),
          ),
        ),
        group(
          'Shape',
          MornyeSegmentedControl(
            labels: [tr('Story'), tr('Square'), tr('Wide')],
            selectedIndex: style.shape.index,
            onChanged: (index) =>
                onChanged(style.copyWith(shape: LyricsCardShape.values[index])),
          ),
        ),
        group(
          'Text size',
          MornyeSegmentedControl(
            labels: [tr('Small'), tr('Auto'), tr('Large')],
            selectedIndex: style.textSize.index,
            onChanged: (index) => onChanged(
              style.copyWith(textSize: LyricsCardTextSize.values[index]),
            ),
          ),
        ),
        group(
          'Alignment',
          MornyeSegmentedControl(
            labels: [tr('Side'), tr('Center')],
            selectedIndex: style.align.index,
            onChanged: (index) =>
                onChanged(style.copyWith(align: LyricsCardAlign.values[index])),
          ),
        ),
      ],
    );
  }
}

/// A cover that fills its place, or a note without one.
class _Cover extends StatelessWidget {
  const _Cover({required this.cover, required this.width});

  final String? cover;
  final int width;

  @override
  Widget build(BuildContext context) {
    const none = ColoredBox(
      color: Color(0xFF3A3A40),
      child: Center(
        child: LookIcon(CupertinoIcons.music_note_2, color: Colors.white54),
      ),
    );
    final image = coverImage(cover);
    return image == null
        ? none
        : Image(
            image: ResizeImage(image, width: width),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => none,
          );
  }
}

const _backgroundLabels = {
  LyricsCardBackground.artwork: 'Artwork',
  LyricsCardBackground.color: 'Cover color',
  LyricsCardBackground.dark: 'Dark',
  LyricsCardBackground.light: 'Light',
};

/// Story-sized lyric cards stay short, like quoting a song rather than
/// reproducing its lyrics.
const lyricsShareMaxLines = 5;

typedef LyricsShareLine = ({String text, bool background});

enum LyricsCardBackground { artwork, color, dark, light }

/// The card's logical size and the scale it is captured at, so the image is
/// 1080 wide (1920 for the wide card) on every device.
enum LyricsCardShape {
  story(Size(360, 640), 3),
  square(Size(360, 360), 3),
  wide(Size(480, 270), 4);

  const LyricsCardShape(this.size, this.pixelRatio);

  final Size size;
  final double pixelRatio;
}

/// Scales the type the card picks for the length of its quote.
enum LyricsCardTextSize {
  small(0.82),
  auto(1),
  large(1.22);

  const LyricsCardTextSize(this.scale);

  final double scale;
}

/// Lines start at the side they read from, or sit centered.
enum LyricsCardAlign { start, center }

/// How the card looks. The last look used is kept for the next share.
class LyricsCardStyle {
  const LyricsCardStyle({
    this.background = LyricsCardBackground.artwork,
    this.shape = LyricsCardShape.story,
    this.textSize = LyricsCardTextSize.auto,
    this.align = LyricsCardAlign.start,
  });

  final LyricsCardBackground background;
  final LyricsCardShape shape;
  final LyricsCardTextSize textSize;
  final LyricsCardAlign align;

  static const _key = 'lyrics_card_style';

  LyricsCardStyle copyWith({
    LyricsCardBackground? background,
    LyricsCardShape? shape,
    LyricsCardTextSize? textSize,
    LyricsCardAlign? align,
  }) => LyricsCardStyle(
    background: background ?? this.background,
    shape: shape ?? this.shape,
    textSize: textSize ?? this.textSize,
    align: align ?? this.align,
  );

  String encode() =>
      [background.name, shape.name, textSize.name, align.name].join(',');

  /// Unknown or missing parts fall back to the default look.
  factory LyricsCardStyle.decode(String? saved) {
    final parts = (saved ?? '').split(',');
    String? part(int index) => index < parts.length ? parts[index] : null;
    const fallback = LyricsCardStyle();
    return LyricsCardStyle(
      background:
          LyricsCardBackground.values.asNameMap()[part(0)] ??
          fallback.background,
      shape: LyricsCardShape.values.asNameMap()[part(1)] ?? fallback.shape,
      textSize:
          LyricsCardTextSize.values.asNameMap()[part(2)] ?? fallback.textSize,
      align: LyricsCardAlign.values.asNameMap()[part(3)] ?? fallback.align,
    );
  }

  static LyricsCardStyle load(SharedPreferences prefs) =>
      LyricsCardStyle.decode(prefs.getString(_key));

  void save(SharedPreferences prefs) => prefs.setString(_key, encode());
}

Map<LyricsCardBackground, LinearGradient> _backgroundSwatches(
  ColorScheme colors,
) => {
  LyricsCardBackground.artwork: const LinearGradient(
    colors: [Color(0xFF8E6BBF), Color(0xFF2C5E8C)],
  ),
  LyricsCardBackground.color: LinearGradient(
    colors: [colors.primary, colors.primaryContainer],
  ),
  LyricsCardBackground.dark: const LinearGradient(
    colors: [Color(0xFF2A2A2A), Color(0xFF0E0E0E)],
  ),
  LyricsCardBackground.light: const LinearGradient(
    colors: [Color(0xFFFFFFFF), Color(0xFFE8E4DC)],
  ),
};

/// The card backgrounds as swatches in one row, for every share card.
class ShareCardBackgroundPicker extends StatelessWidget {
  const ShareCardBackgroundPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final LyricsCardBackground value;
  final ValueChanged<LyricsCardBackground> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final swatches = _backgroundSwatches(colors);
    final morph = _motion(context, MornyeMotion.fast);
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: ShapeDecoration(
        color: colors.surfaceContainerHigh,
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          for (final option in LyricsCardBackground.values)
            Expanded(
              child: Semantics(
                button: true,
                selected: option == value,
                inMutuallyExclusiveGroup: true,
                label: tr(_backgroundLabels[option]!),
                child: Tooltip(
                  message: tr(_backgroundLabels[option]!),
                  excludeFromSemantics: true,
                  // The whole cell stays tappable; the ripple lives inside
                  // the swatch so it takes the swatch's shape.
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(option),
                    child: SizedBox(
                      height: 52,
                      child: Center(
                        // The chosen swatch morphs from a circle into a larger
                        // rounded square, the Expressive selection cue.
                        child: AnimatedContainer(
                          duration: morph.duration,
                          curve: morph.curve,
                          width: option == value ? 42 : 32,
                          height: option == value ? 42 : 32,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              option == value ? 14 : 17,
                            ),
                            gradient: swatches[option],
                            border: Border.all(
                              color: option == value
                                  ? colors.primary
                                  : colors.outlineVariant,
                              width: option == value ? 2.5 : 1,
                            ),
                          ),
                          child: Material(
                            type: MaterialType.transparency,
                            child: InkWell(
                              onTap: () => onChanged(option),
                              child: Center(
                                child: option == value
                                    ? LookIcon(
                                        CupertinoIcons.check_mark,
                                        size: 20,
                                        color:
                                            option == LyricsCardBackground.light
                                            ? const Color(0xFF111111)
                                            : Colors.white,
                                      )
                                    : option == LyricsCardBackground.artwork
                                    ? const LookIcon(
                                        CupertinoIcons.photo,
                                        size: 16,
                                        color: Colors.white,
                                      )
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SelectionCount extends StatelessWidget {
  const _SelectionCount({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final active = count > 0;
    final tint = _motion(context, MornyeMotion.effectsFast);
    return AnimatedContainer(
      duration: tint.duration,
      curve: tint.curve,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: ShapeDecoration(
        color: active ? colors.primaryContainer : colors.surfaceContainerHigh,
        shape: const StadiumBorder(),
      ),
      child: Text(
        '$count/$lyricsShareMaxLines',
        style: theme.textTheme.labelLarge?.copyWith(
          color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _LineChoice extends StatelessWidget {
  const _LineChoice({
    super.key,
    required this.line,
    required this.selected,
    required this.first,
    required this.last,
    required this.onTap,
  });

  final LyricsShareLine line;
  final bool selected;
  final bool first;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // Segmented list: rows sit 2dp apart with large outer corners and small
    // inner ones; a selected row rounds fully and turns tonal.
    const outer = Radius.circular(20);
    const inner = Radius.circular(6);
    final radius = selected
        ? const BorderRadius.all(outer)
        : BorderRadius.vertical(
            top: first ? outer : inner,
            bottom: last ? outer : inner,
          );
    final reshape = _motion(context, MornyeMotion.standard);
    final check = _motion(context, MornyeMotion.fast);
    Widget content(Color ink) => ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            AnimatedContainer(
              duration: check.duration,
              curve: check.curve,
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: selected ? colors.primary : null,
                borderRadius: BorderRadius.circular(selected ? 8 : 12),
                border: selected
                    ? null
                    : Border.all(color: colors.outline, width: 2),
              ),
              child: selected
                  ? LookIcon(
                      CupertinoIcons.check_mark,
                      size: 18,
                      color: colors.onPrimary,
                    )
                  : null,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                line.text,
                textDirection: strongTextDirection(line.text),
                style:
                    (line.background
                            ? theme.textTheme.bodyMedium
                            : theme.textTheme.bodyLarge)
                        ?.copyWith(color: ink),
              ),
            ),
          ],
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 2),
      child: MergeSemantics(
        child: Semantics(
          checked: selected,
          child: AnimatedContainer(
            duration: reshape.duration,
            curve: reshape.curve,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: selected
                  ? colors.secondaryContainer
                  : colors.surfaceContainerLow,
              borderRadius: radius,
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: onTap,
                child: content(
                  selected ? colors.onSecondaryContainer : colors.onSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The shared image: quoted lines over a background derived from the cover.
/// It has a fixed logical size so the export never depends on the device.
class LyricsShareCard extends StatelessWidget {
  const LyricsShareCard({
    super.key,
    required this.title,
    required this.artist,
    required this.cover,
    required this.lines,
    required this.background,
    this.shape = LyricsCardShape.story,
    this.textSize = LyricsCardTextSize.auto,
    this.align = LyricsCardAlign.start,
    this.coverColor,
    this.placeholder,
  });

  final String title;
  final String artist;
  final String? cover;
  final List<LyricsShareLine> lines;
  final LyricsCardBackground background;
  final LyricsCardShape shape;
  final LyricsCardTextSize textSize;
  final LyricsCardAlign align;

  /// Average cover color for [LyricsCardBackground.color].
  final Color? coverColor;

  /// Shown faintly in the preview while no line is selected.
  final String? placeholder;

  /// Larger type for short quotes, smaller for long ones, so every selection
  /// fills the card comfortably.
  static double fontSizeFor(List<LyricsShareLine> lines) {
    final length = lines.fold<int>(0, (sum, line) => sum + line.text.length);
    if (length <= 40) return 36;
    if (length <= 90) return 31;
    if (length <= 160) return 26;
    return 22;
  }

  @override
  Widget build(BuildContext context) {
    final light = background == LyricsCardBackground.light;
    final foreground = light ? const Color(0xFF111111) : Colors.white;
    final secondary = foreground.withValues(alpha: 0.7);
    // A card shrunk to fit keeps the side its first line reads from. Each
    // line reads in its own direction.
    final cardDirection =
        lines
            .map((line) => strongTextDirection(line.text))
            .nonNulls
            .firstOrNull ??
        Directionality.of(context);
    final song = _song(foreground, secondary);
    final brand = ShareCardBrand(foreground: foreground, light: light);
    final side = align == LyricsCardAlign.center
        ? Alignment.center
        : AlignmentDirectional.centerStart.resolve(cardDirection);
    return MediaQuery.withNoTextScaling(
      child: SizedBox.fromSize(
        size: shape.size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ShareCardBackdrop(
              background: background,
              cover: cover,
              coverColor: coverColor,
            ),
            if (shape != LyricsCardShape.story)
              // The square and wide cards have no room for the story's inner
              // panel: the quote takes what the song and the mark leave.
              Padding(
                padding: EdgeInsets.all(
                  shape == LyricsCardShape.wide ? 22 : 26,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: song),
                        if (shape == LyricsCardShape.wide) ...[
                          const SizedBox(width: 12),
                          brand,
                        ],
                      ],
                    ),
                    const SizedBox(height: 14),
                    Expanded(
                      child: Align(
                        alignment: side,
                        child: _quote(
                          foreground,
                          secondary,
                          cardDirection,
                          width:
                              shape.size.width -
                              (shape == LyricsCardShape.wide ? 44 : 52),
                          alignment: side,
                        ),
                      ),
                    ),
                    if (shape == LyricsCardShape.square) ...[
                      const SizedBox(height: 12),
                      Align(alignment: side, child: brand),
                    ],
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 40, 28, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Spacer(),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: foreground.withValues(
                          alpha: light ? 0.06 : 0.12,
                        ),
                        borderRadius: BorderRadius.circular(28),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          song,
                          const SizedBox(height: 22),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 380),
                            child: _quote(
                              foreground,
                              secondary,
                              cardDirection,
                              width: shape.size.width - 100,
                              alignment: align == LyricsCardAlign.center
                                  ? Alignment.topCenter
                                  : AlignmentDirectional.topStart.resolve(
                                      cardDirection,
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Center(child: brand),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// The cover with the song's title and artist.
  Widget _song(Color foreground, Color secondary) {
    final size = shape == LyricsCardShape.story ? 52.0 : 44.0;
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox.square(
            dimension: size,
            child: _Cover(cover: cover, width: 156),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: foreground,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (artist.isNotEmpty)
                Text(
                  artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: secondary, fontSize: 13),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// The quoted lines, [width] wide and shrunk to fit the room they get.
  Widget _quote(
    Color foreground,
    Color secondary,
    TextDirection cardDirection, {
    required double width,
    required Alignment alignment,
  }) {
    final wanted = fontSizeFor(lines) * textSize.scale;
    final textAlign = align == LyricsCardAlign.center ? TextAlign.center : null;
    TextStyle style(LyricsShareLine line, double size) => TextStyle(
      color: line.background ? secondary : foreground,
      fontSize: line.background ? size * 0.72 : size,
      height: 1.2,
      fontWeight: line.background ? FontWeight.w400 : FontWeight.w500,
      letterSpacing: -0.2,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final base = DefaultTextStyle.of(context).style;
        final directions = [
          for (final line in lines)
            strongTextDirection(line.text) ?? cardDirection,
        ];
        final painter = TextPainter();
        double heightAt(double size) {
          var height = 0.0;
          for (var i = 0; i < lines.length; i++) {
            final line = lines[i];
            painter
              ..text = TextSpan(
                text: line.text,
                style: base.merge(style(line, size)),
              )
              ..textDirection = directions[i]
              ..layout(maxWidth: width);
            height += painter.height + 6;
          }
          return height;
        }

        // A long quote takes smaller type before the block is shrunk as a
        // whole, so its lines keep the card's full width. Binary search the
        // exact 1-pt step where the block fits instead of stepping linearly.
        final rawSteps = (wanted - wanted * 0.5).ceil();
        final maxSteps = rawSteps > 0 ? rawSteps : 0;
        var fontSize = wanted;
        if (lines.isNotEmpty &&
            maxSteps > 0 &&
            heightAt(wanted) > constraints.maxHeight) {
          var low = 1;
          var high = maxSteps;
          while (low < high) {
            final mid = (low + high) >> 1;
            if (heightAt(wanted - mid) <= constraints.maxHeight) {
              high = mid;
            } else {
              low = mid + 1;
            }
          }
          fontSize = wanted - low;
        }
        painter.dispose();
        return FittedBox(
          fit: BoxFit.scaleDown,
          alignment: alignment,
          child: SizedBox(
            width: width,
            child: lines.isEmpty
                ? Text(
                    placeholder ?? '',
                    textAlign: textAlign,
                    style: TextStyle(
                      color: foreground.withValues(alpha: 0.4),
                      fontSize: 20,
                      fontWeight: FontWeight.w500,
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final line in lines)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            line.text,
                            textAlign: textAlign,
                            textDirection:
                                strongTextDirection(line.text) ?? cardDirection,
                            style: style(line, fontSize),
                          ),
                        ),
                    ],
                  ),
          ),
        );
      },
    );
  }
}

/// The app's mark and name on a share card.
class ShareCardBrand extends StatelessWidget {
  const ShareCardBrand({
    super.key,
    required this.foreground,
    required this.light,
  });

  final Color foreground;

  /// The card is on [LyricsCardBackground.light].
  final bool light;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsetsDirectional.fromSTEB(6, 6, 14, 6),
    decoration: ShapeDecoration(
      color: foreground.withValues(alpha: light ? 0.06 : 0.14),
      shape: const StadiumBorder(),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // The asset is the bare mark, so it only needs the card's text
        // color.
        Image.asset(
          'assets/images/noctune_mark.png',
          width: 26,
          height: 26,
          color: foreground,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
        const SizedBox(width: 8),
        Text(
          tr('NocTune'),
          style: TextStyle(
            color: foreground,
            fontSize: 13,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.1,
          ),
        ),
      ],
    ),
  );
}

/// A share card's [background], filling the card.
class ShareCardBackdrop extends StatelessWidget {
  const ShareCardBackdrop({
    super.key,
    required this.background,
    this.cover,
    this.coverColor,
  });

  final LyricsCardBackground background;

  /// The cover that [LyricsCardBackground.artwork] blurs.
  final String? cover;

  /// Average cover color for [LyricsCardBackground.color].
  final Color? coverColor;

  static final _artworkBlur = ImageFilter.blur(
    sigmaX: 36,
    sigmaY: 36,
    tileMode: TileMode.mirror,
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    switch (background) {
      case LyricsCardBackground.artwork:
        return RepaintBoundary(
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Color(0xFF1B1B1F)),
              ImageFiltered(
                imageFilter: _artworkBlur,
                child: Transform.scale(
                  scale: 1.3,
                  child: _Cover(cover: cover, width: 360),
                ),
              ),
              const ColoredBox(color: Color(0x47000000)),
            ],
          ),
        );
      case LyricsCardBackground.color:
        final hsl = HSLColor.fromColor(coverColor ?? scheme.primary);
        final base = hsl.withSaturation(hsl.saturation.clamp(0.25, 0.6));
        return DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                base.withLightness(0.44).toColor(),
                base.withLightness(0.2).toColor(),
              ],
            ),
          ),
        );
      case LyricsCardBackground.dark:
        return const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF26262B), Color(0xFF0B0B0D)],
            ),
          ),
        );
      case LyricsCardBackground.light:
        return const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFFFFFFF), Color(0xFFEDE9E1)],
            ),
          ),
        );
    }
  }
}
