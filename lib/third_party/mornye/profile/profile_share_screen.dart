// From Mornye (lib/screens/settings/profile_share_screen.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only the phone's glass look, with NocTune's pictures and mark.

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show BoxHitTestResult, RenderProxyBox, TransformLayer;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../app/providers.dart';
import '../../../core/theme/cover_accent.dart' show averageColor;
import '../../../core/tr.dart';
import '../../../core/widgets/artwork.dart';
import '../../../features/library/cover_file.dart';
import '../../../features/lyrics/lyrics_share_screen.dart';
import '../../../features/profile/profile_avatar.dart';
import '../../../features/profile/user_profile.dart';
import '../../../features/settings/settings_page_frame.dart'
    show showSettingsMessage;
import '../../spotiflac/mornye_chrome.dart';
import '../action_button.dart';
import '../material/look_icon.dart';
import '../widget_capture.dart';
import 'profile_overview.dart';
import 'profile_words.dart';

/// What a profile card can show.
enum ProfileCardPart {
  identity,
  highlights,
  traits,
  taste,
  artists,
  tracks,
  sound,
}

/// How the profile card looks and what it shows. The last choice is kept
/// for the next share.
class ProfileCardStyle {
  const ProfileCardStyle({
    this.background = LyricsCardBackground.color,
    this.shape = LyricsCardShape.story,
    this.parts = defaultParts,
  });

  static const defaultParts = {
    ProfileCardPart.identity,
    ProfileCardPart.highlights,
    ProfileCardPart.traits,
    ProfileCardPart.taste,
    ProfileCardPart.artists,
    ProfileCardPart.tracks,
  };

  /// The shapes a profile fits: the wide card has no room for it.
  static const shapes = [LyricsCardShape.story, LyricsCardShape.square];

  final LyricsCardBackground background;
  final LyricsCardShape shape;
  final Set<ProfileCardPart> parts;

  static const _key = 'profile_card_style';

  ProfileCardStyle copyWith({
    LyricsCardBackground? background,
    LyricsCardShape? shape,
    Set<ProfileCardPart>? parts,
  }) => ProfileCardStyle(
    background: background ?? this.background,
    shape: shape ?? this.shape,
    parts: parts ?? this.parts,
  );

  ProfileCardStyle toggled(ProfileCardPart part) => copyWith(
    parts: parts.contains(part) ? ({...parts}..remove(part)) : {...parts, part},
  );

  String encode() => [
    background.name,
    shape.name,
    [
      for (final part in ProfileCardPart.values)
        if (parts.contains(part)) part.name,
    ].join('|'),
  ].join(',');

  /// Unknown or missing parts fall back to the default look.
  factory ProfileCardStyle.decode(String? saved) {
    final fields = (saved ?? '').split(',');
    String? field(int index) => index < fields.length ? fields[index] : null;
    const fallback = ProfileCardStyle();
    final shape = LyricsCardShape.values.asNameMap()[field(1)];
    final names = field(2);
    final known = ProfileCardPart.values.asNameMap();
    return ProfileCardStyle(
      background:
          LyricsCardBackground.values.asNameMap()[field(0)] ??
          fallback.background,
      shape: shapes.contains(shape) ? shape! : fallback.shape,
      parts: names == null
          ? fallback.parts
          : {for (final name in names.split('|')) ?known[name]},
    );
  }

  static ProfileCardStyle load(SharedPreferences prefs) =>
      ProfileCardStyle.decode(prefs.getString(_key));

  void save(SharedPreferences prefs) => prefs.setString(_key, encode());
}

/// Opens the profile card editor for [overview], with the traits [rhythm]
/// bears out.
Future<void> openProfileShare(
  BuildContext context, {
  required UserProfile profile,
  required ProfileOverview overview,
  ProfileRhythm? rhythm,
}) => Navigator.of(context, rootNavigator: true).push(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => ProfileShareScreen(
      profile: profile,
      overview: overview,
      traits: profileTraits(overview, rhythm: rhythm, limit: 4),
    ),
  ),
);

class ProfileShareScreen extends ConsumerStatefulWidget {
  const ProfileShareScreen({
    super.key,
    required this.profile,
    required this.overview,
    this.traits = const [],
  });

  final UserProfile profile;
  final ProfileOverview overview;
  final List<ProfileTraitFact> traits;

  @override
  ConsumerState<ProfileShareScreen> createState() => _ProfileShareScreenState();
}

class _ProfileShareScreenState extends ConsumerState<ProfileShareScreen> {
  final _cardKey = GlobalKey();
  late ProfileCardStyle _style = ProfileCardStyle.load(
    ref.read(sharedPreferencesProvider),
  );
  Color? _coverColor;
  bool _busy = false;

  /// The cover the artwork and color backgrounds come from.
  String? get _artwork =>
      widget.overview.allTime.topAlbums.firstOrNull?.artwork ??
      widget.overview.summary.tracks.firstOrNull?.track.artwork;

  @override
  void initState() {
    super.initState();
    if (coverImage(_artwork) case final cover?) {
      unawaited(
        averageColor(cover).then((color) {
          if (mounted) setState(() => _coverColor = color);
        }),
      );
    }
  }

  void _restyle(ProfileCardStyle style) {
    setState(() => _style = style);
    style.save(ref.read(sharedPreferencesProvider));
  }

  /// The parts this record has something for.
  List<ProfileCardPart> get _offered {
    final overview = widget.overview;
    return [
      for (final part in ProfileCardPart.values)
        if (switch (part) {
          ProfileCardPart.traits => widget.traits.isNotEmpty,
          ProfileCardPart.taste => overview.genres.isNotEmpty,
          ProfileCardPart.artists => overview.allTime.topArtists.isNotEmpty,
          ProfileCardPart.tracks => overview.summary.tracks.isNotEmpty,
          ProfileCardPart.sound => overview.sound.qualityMilliseconds > 0,
          ProfileCardPart.identity || ProfileCardPart.highlights => true,
        })
          part,
    ];
  }

  /// Makes the picture and hands it to [use], whose answer is said.
  Future<void> _make(
    BuildContext context,
    Future<String?> Function(Uint8List picture) use,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    final failed = tr("Couldn't create the profile image");
    String? message;
    try {
      // A style change or a cover color can still be waiting for paint.
      await WidgetsBinding.instance.endOfFrame;
      final picture = await captureBoundaryToPng(
        _cardKey,
        pixelRatio: _style.shape.pixelRatio,
      );
      message = picture == null ? failed : await use(picture);
    } on Exception {
      message = failed;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (message != null && context.mounted) {
      showSettingsMessage(context, message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.profile.name.trim();
    return ShareCardEditor(
      title: tr('Share profile'),
      preview: ShareCardPreview(
        cardKey: _cardKey,
        shape: _style.shape,
        child: ProfileShareCard(
          profile: widget.profile,
          overview: widget.overview,
          traits: widget.traits,
          style: _style,
          artwork: _artwork,
          coverColor: _coverColor,
        ),
      ),
      controls: [Expanded(flex: 5, child: _stylePane(context))],
      onSave: _busy
          ? null
          : (context) => _make(
              context,
              (picture) async =>
                  await savePicture(
                    picture,
                    name.isEmpty ? 'profile' : '$name profile',
                  )
                  ? tr('Profile card saved')
                  : null,
            ),
      onShare: _busy
          ? null
          : (context) => _make(context, (picture) async {
              await sharePicture(picture, tr('My listening profile'));
              return null;
            }),
    );
  }

  /// What the card shows, its background and its shape.
  Widget _stylePane(BuildContext context) {
    final theme = Theme.of(context);
    final label = theme.textTheme.titleSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget group(String title, Widget choice) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 8, bottom: 8),
            child: Text(title, style: label),
          ),
          choice,
        ],
      ),
    );
    final names = {
      ProfileCardPart.identity: (tr('Name and photo'), CupertinoIcons.person),
      ProfileCardPart.highlights: (tr('Highlights'), Icons.insights_outlined),
      ProfileCardPart.traits: (
        tr('Listener type'),
        CupertinoIcons.wand_stars,
      ),
      ProfileCardPart.taste: (tr('Music taste'), Icons.donut_large_outlined),
      ProfileCardPart.artists: (tr('Top artists'), CupertinoIcons.mic),
      ProfileCardPart.tracks: (tr('Top songs'), CupertinoIcons.music_note),
      ProfileCardPart.sound: (tr('Sound quality'), CupertinoIcons.waveform),
    };
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      children: [
        group(
          tr('Show'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final part in _offered)
                MornyeChoiceChip(
                  label: names[part]!.$1,
                  leading: LookIcon(names[part]!.$2, size: 18),
                  selected: _style.parts.contains(part),
                  exclusive: false,
                  onSelected: () => _restyle(_style.toggled(part)),
                ),
            ],
          ),
        ),
        group(
          tr('Background'),
          ShareCardBackgroundPicker(
            value: _style.background,
            onChanged: (value) => _restyle(_style.copyWith(background: value)),
          ),
        ),
        group(
          tr('Shape'),
          MornyeSegmentedControl(
            labels: [tr('Story'), tr('Square')],
            selectedIndex: ProfileCardStyle.shapes.indexOf(_style.shape),
            onChanged: (index) => _restyle(
              _style.copyWith(shape: ProfileCardStyle.shapes[index]),
            ),
          ),
        ),
      ],
    );
  }
}

/// The profile on one image, as [style] picks: the listener on the card's
/// one decorative shape, the listener type as the headline, figures, the
/// genres in their colors, the top artists and songs and the sound quality.
/// Every part sits straight on the backdrop, set apart by a hairline, not by
/// surfaces of its own. Its layout ignores the device, so every phone makes
/// the same card.
class ProfileShareCard extends StatelessWidget {
  const ProfileShareCard({
    super.key,
    required this.profile,
    required this.overview,
    this.traits = const [],
    this.style = const ProfileCardStyle(),
    this.artwork,
    this.coverColor,
  });

  final UserProfile profile;
  final ProfileOverview overview;
  final List<ProfileTraitFact> traits;
  final ProfileCardStyle style;

  /// The cover behind [LyricsCardBackground.artwork].
  final String? artwork;

  /// The cover's average color, for [LyricsCardBackground.color].
  final Color? coverColor;

  /// Genres with a hue of their own on the card; the rest share Other.
  static const _genres = 5;

  /// The genre shares as hues on [brightness], biggest first.
  List<_SharePart> _genreParts(BuildContext context, Brightness brightness) {
    final genres = overview.genres.take(_genres).toList();
    final total = overview.genreMilliseconds;
    final other =
        total - genres.fold<int>(0, (sum, genre) => sum + genre.milliseconds);
    return [
      for (final (index, genre) in genres.indexed)
        (
          label: genre.name,
          milliseconds: genre.milliseconds,
          color: HiResSongColors.on(brightness, index),
        ),
      if (other > 0)
        (
          label: tr('Other'),
          milliseconds: other,
          color: brightness == Brightness.light
              ? const Color(0x55111111)
              : const Color(0x66FFFFFF),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final light = style.background == LyricsCardBackground.light;
    final ink = _Ink(
      foreground: light ? const Color(0xFF111111) : Colors.white,
      brightness: light ? Brightness.light : Brightness.dark,
      story: style.shape == LyricsCardShape.story,
    );
    final size = style.shape.size;
    final padding = ink.story
        ? const EdgeInsets.fromLTRB(24, 28, 24, 22)
        : const EdgeInsets.all(20);
    final parts = style.parts;
    final genres = _genreParts(context, ink.brightness);
    final artists =
        parts.contains(ProfileCardPart.artists) &&
        overview.allTime.topArtists.isNotEmpty;
    final tracks =
        parts.contains(ProfileCardPart.tracks) &&
        overview.summary.tracks.isNotEmpty;
    final both = artists && tracks;
    final rows = both || !ink.story ? 3 : 5;
    final highlights = parts.contains(ProfileCardPart.highlights)
        ? _highlights(context, ink)
        : null;
    // Each part with about how tall it is, to balance the square's columns.
    // The square keeps the figures above its columns, at full width.
    final sections = <(Widget, double)>[
      if (parts.contains(ProfileCardPart.traits) && traits.isNotEmpty)
        (_traits(context, ink), 120),
      if (highlights != null && ink.story) (highlights, 80),
      if (parts.contains(ProfileCardPart.taste) && genres.isNotEmpty)
        (
          _Section(
            ink: ink,
            title: tr('Music taste'),
            child: _ShareParts(
              ink: ink,
              total: overview.genreMilliseconds,
              parts: genres,
            ),
          ),
          80,
        ),
      // The story sets both lists side by side.
      if (both && ink.story)
        (
          _Beside(
            ink: ink,
            start: _artists(context, ink, rows, compact: true),
            end: _tracks(context, ink, rows, compact: true),
          ),
          30 + rows * 38,
        )
      else ...[
        if (artists) (_artists(context, ink, rows), 30 + rows * 44),
        if (tracks) (_tracks(context, ink, rows), 30 + rows * 44),
      ],
      if (parts.contains(ProfileCardPart.sound) &&
          overview.sound.qualityMilliseconds > 0)
        (_sound(context, ink), 70),
    ];
    Widget stack(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (index, child) in children.indexed) ...[
          if (index > 0)
            ProfileCardHairline(color: ink.hairline, inset: ink.inset),
          child,
        ],
      ],
    );
    final Widget body;
    if (!ink.story && sections.length >= 3) {
      // The square sets its parts in two columns, each to the shorter one.
      final columns = [<Widget>[], <Widget>[]];
      final heights = [0.0, 0.0];
      for (final (section, height) in sections) {
        final column = heights[0] <= heights[1] ? 0 : 1;
        columns[column].add(section);
        heights[column] += height;
      }
      body = _Beside(
        ink: ink,
        start: stack(columns[0]),
        end: stack(columns[1]),
      );
    } else {
      body = stack([for (final (section, _) in sections) section]);
    }
    // The card sets its own type, so it reads the same wherever it is drawn.
    return MediaQuery.withNoTextScaling(
      child: DefaultTextStyle(
        style: Theme.of(context).textTheme.bodyMedium ?? const TextStyle(),
        child: SizedBox.fromSize(
          size: size,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ShareCardBackdrop(
                background: style.background,
                cover: artwork,
                coverColor: coverColor,
              ),
              Padding(
                padding: padding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Everything chosen stays on the card: too much for its
                    // shape shrinks instead of being cut.
                    Expanded(
                      child: _FitCard(
                        child: stack([
                          _identity(context, ink),
                          if (highlights != null && !ink.story) highlights,
                          body,
                        ]),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ShareCardBrand(foreground: ink.foreground, light: light),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The photo (or the app's sound mark) on the card's one decorative
  /// shape, the name and since when.
  Widget _identity(BuildContext context, _Ink ink) {
    final name = profile.name.trim();
    final shown = style.parts.contains(ProfileCardPart.identity);
    final since = overview.since;
    final stage = ink.story ? 84.0 : 64.0;
    final inner = stage * 0.7;
    return Row(
      children: [
        SizedBox.square(
          dimension: stage,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: ClipOval(child: ColoredBox(color: ink.stage)),
              ),
              shown
                  ? ProfileAvatar(
                      name: profile.name,
                      photoPath: profile.photoPath,
                      shape: profile.shape,
                      size: inner,
                    )
                  : LookIcon(
                      Icons.graphic_eq,
                      size: inner * 0.6,
                      color: ink.foreground,
                    ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                shown && name.isNotEmpty ? name : tr('My listening'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: ink.foreground,
                  fontSize: ink.story ? 24 : 20,
                  fontWeight: FontWeight.w600,
                  height: 1.15,
                  letterSpacing: -0.3,
                ),
              ),
              if (since != null) ...[
                const SizedBox(height: 2),
                Text(
                  tr('Listening since {date}', {
                    'date': DateFormat.yMMMM(dateLanguage).format(since),
                  }),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: ink.secondary, fontSize: 13),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// The leading listener type as the headline with what bears it out, and
  /// the others in one line under it.
  Widget _traits(BuildContext context, _Ink ink) {
    final lead = traits.first;
    return _Section(
      ink: ink,
      title: tr('Listener type'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            profileTraitName(lead),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: ink.foreground,
              fontSize: ink.story ? 34 : 28,
              fontWeight: FontWeight.w600,
              height: 1.1,
              letterSpacing: -0.6,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            profileTraitBody(lead),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: ink.secondary, fontSize: 13, height: 1.3),
          ),
          if (traits.length > 1) ...[
            const SizedBox(height: 8),
            Text(
              [for (final fact in traits.skip(1)) profileTraitName(fact)]
                  .join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: ink.foreground,
                fontSize: 13,
                fontWeight: FontWeight.w500,
                height: 1.3,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _highlights(BuildContext context, _Ink ink) {
    final number = NumberFormat.decimalPattern(appLanguage);
    final summary = overview.summary;
    final figures = [
      (profileDuration(summary.milliseconds), tr('Listening time')),
      (number.format(summary.tracks.length), tr('Songs played')),
      (number.format(overview.allTime.topArtists.length), tr('Artists played')),
    ];
    // Listening time is the big figure; songs and artists follow smaller.
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (final (index, (value, label)) in figures.indexed) ...[
          if (index > 0) SizedBox(width: ink.gap),
          Expanded(
            flex: index == 0 ? 2 : 1,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    value,
                    maxLines: 1,
                    style: TextStyle(
                      color: ink.foreground,
                      fontSize: index == 0
                          ? (ink.story ? 56 : 44)
                          : (ink.story ? 26 : 22),
                      fontWeight: FontWeight.w500,
                      height: 1.05,
                      letterSpacing: index == 0 ? -1.5 : -0.5,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: ink.secondary, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _sound(BuildContext context, _Ink ink) {
    final sound = overview.sound;
    final format = sound.formats.isEmpty ? null : sound.formats.first.name;
    return _Section(
      ink: ink,
      title: tr('Sound quality'),
      trailing: format,
      child: _ShareParts(
        ink: ink,
        total: sound.qualityMilliseconds,
        parts: [
          for (final tier in ProfileQuality.values)
            if ((sound.quality[tier] ?? 0) > 0)
              (
                label: profileQualityName(tier),
                milliseconds: sound.quality[tier]!,
                color: profileQualityColor(
                  ink.brightness,
                  tier,
                  lossy: ink.foreground.withValues(alpha: 0.4),
                ),
              ),
        ],
      ),
    );
  }

  Widget _artists(
    BuildContext context,
    _Ink ink,
    int rows, {
    bool compact = false,
  }) {
    final artwork = overview.summary.artistArtwork;
    return _Section(
      ink: ink,
      title: tr('Top artists'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (index, artist)
              in overview.allTime.topArtists.take(rows).indexed)
            _ShareRow(
              ink: ink,
              rank: index + 1,
              artwork: artwork[artist.key],
              round: true,
              compact: compact,
              title: artist.key,
              detail: profileDuration(artist.value),
            ),
        ],
      ),
    );
  }

  Widget _tracks(
    BuildContext context,
    _Ink ink,
    int rows, {
    bool compact = false,
  }) => _Section(
    ink: ink,
    title: tr('Top songs'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, total) in overview.summary.tracks.take(rows).indexed)
          _ShareRow(
            ink: ink,
            rank: index + 1,
            artwork: total.track.artwork,
            compact: compact,
            title: total.track.title,
            detail: total.track.artist.trim().isEmpty
                ? tr('Unknown Artist')
                : total.track.artist,
          ),
      ],
    ),
  );
}

/// The card's text colors and the surface its chart colors are made for.
class _Ink {
  const _Ink({
    required this.foreground,
    required this.brightness,
    required this.story,
  });

  final Color foreground;
  final Brightness brightness;

  /// The tall story shape, which gets larger type.
  final bool story;

  bool get light => brightness == Brightness.light;
  Color get secondary => foreground.withValues(alpha: 0.72);

  /// The tone of the card's one decorative shape, behind the photo.
  Color get stage => foreground.withValues(alpha: light ? 0.08 : 0.14);

  /// The space between the figures of one part.
  double get gap => story ? 22 : 16;

  /// The line between parts: thin and see-through, so the card stays one
  /// surface.
  Color get hairline => foreground.withValues(alpha: light ? 0.12 : 0.16);

  /// The space on each side of that line.
  double get inset => story ? 14 : 10;
}

/// The line between two parts of the card, across by default.
class ProfileCardHairline extends StatelessWidget {
  const ProfileCardHairline({
    super.key,
    required this.color,
    required this.inset,
    this.upright = false,
  });

  final Color color;

  /// The space on each side of the line.
  final double inset;

  /// Between two parts that sit side by side.
  final bool upright;

  @override
  Widget build(BuildContext context) => Padding(
    padding: upright
        ? EdgeInsets.symmetric(horizontal: inset)
        : EdgeInsets.symmetric(vertical: inset),
    child: SizedBox(
      width: upright ? 1 : null,
      height: upright ? null : 1,
      child: ColoredBox(color: color),
    ),
  );
}

/// Two parts side by side with a line between them, as tall as the taller.
class _Beside extends StatelessWidget {
  const _Beside({required this.ink, required this.start, required this.end});

  final _Ink ink;
  final Widget start;
  final Widget end;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: start),
        ProfileCardHairline(
          color: ink.hairline,
          inset: ink.inset,
          upright: true,
        ),
        Expanded(child: end),
      ],
    ),
  );
}

/// A part of the card: a title, [trailing] text and [child] under it, on
/// the backdrop itself.
class _Section extends StatelessWidget {
  const _Section({
    required this.ink,
    required this.title,
    required this.child,
    this.trailing,
  });

  final _Ink ink;
  final String title;
  final Widget child;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final trailing = this.trailing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: ink.foreground,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (trailing != null)
              Text(
                trailing,
                style: TextStyle(
                  color: ink.secondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        child,
      ],
    );
  }
}

/// Sets [child] at the card's width and, when that is too tall, at a wider
/// width it then scales down, so the content always fills the card's width.
class _FitCard extends SingleChildRenderObjectWidget {
  const _FitCard({required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFitCard();
}

class _RenderFitCard extends RenderProxyBox {
  double _scale = 1;

  @override
  void performLayout() {
    size = constraints.biggest;
    final child = this.child;
    if (child == null) return;
    // Whether [width], scaled to the card's width, is short enough.
    bool fits(double width) {
      child.layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
      return child.size.height * size.width / width <= size.height;
    }

    var width = size.width;
    if (!fits(width) && size.height > 0) {
      // Too tall at the card's width: search the narrowest width that fits.
      var low = width;
      var high = width * child.size.height / size.height;
      while (!fits(high)) {
        low = high;
        high *= 1.25;
      }
      for (var step = 0; step < 6; step++) {
        final middle = (low + high) / 2;
        fits(middle) ? high = middle : low = middle;
      }
      width = high;
      fits(width);
    }
    _scale = math.min(
      1.0,
      math.min(size.width / width, size.height / child.size.height),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    layer = context.pushTransform(
      needsCompositing,
      offset,
      Matrix4.diagonal3Values(_scale, _scale, 1),
      (context, offset) => context.paintChild(child, offset),
      oldLayer: layer as TransformLayer?,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.scaleByDouble(_scale, _scale, 1, 1);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintTransform(
        transform: Matrix4.diagonal3Values(_scale, _scale, 1),
        position: position,
        hitTest: (result, position) =>
            child?.hitTest(result, position: position) ?? false,
      );
}

typedef _SharePart = ({String label, int milliseconds, Color color});

/// A share bar with a legend of each part and its share.
class _ShareParts extends StatelessWidget {
  const _ShareParts({
    required this.ink,
    required this.total,
    required this.parts,
  });

  final _Ink ink;
  final int total;
  final List<_SharePart> parts;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          height: ink.story ? 14 : 12,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, part) in parts.indexed) ...[
                if (index > 0) const SizedBox(width: 2),
                Expanded(
                  flex: (part.milliseconds * 1000 / total).round().clamp(
                    1,
                    1000,
                  ),
                  child: ColoredBox(color: part.color),
                ),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 12,
        runSpacing: 4,
        children: [
          for (final part in parts)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: part.color,
                    shape: const CircleBorder(),
                  ),
                  child: const SizedBox.square(dimension: 8),
                ),
                const SizedBox(width: 5),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: '${part.label} '),
                      TextSpan(
                        text: profilePercent(part.milliseconds / total),
                        style: TextStyle(
                          color: ink.foreground,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  style: TextStyle(color: ink.secondary, fontSize: 12),
                ),
              ],
            ),
        ],
      ),
    ],
  );
}

class _ShareRow extends StatelessWidget {
  const _ShareRow({
    required this.ink,
    required this.rank,
    required this.artwork,
    required this.title,
    required this.detail,
    this.round = false,
    this.compact = false,
  });

  final _Ink ink;
  final int rank;
  final String? artwork;
  final String title;
  final String detail;

  /// The artist shape instead of a cover's rounded square.
  final bool round;

  /// Smaller, for a list that shares its row with another.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final image = SizedBox.square(
      dimension: compact ? 30 : 36,
      child: round && artwork == null
          ? ColoredBox(
              color: ink.foreground.withValues(alpha: 0.16),
              child: LookIcon(
                Icons.person_outline,
                size: 18,
                color: ink.foreground,
              ),
            )
          : Artwork(path: artwork, size: compact ? 30 : 36, radius: 0),
    );
    return SizedBox(
      height: compact ? 38 : 44,
      child: Row(
        children: [
          SizedBox(
            width: compact ? 16 : 20,
            child: Text(
              '$rank',
              style: TextStyle(
                color: rank == 1 ? ink.foreground : ink.secondary,
                fontSize: 13,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          round
              ? ClipOval(child: image)
              : ClipRRect(borderRadius: BorderRadius.circular(8), child: image),
          SizedBox(width: compact ? 8 : 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink.foreground,
                    fontSize: compact ? 12.5 : 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink.secondary,
                    fontSize: compact ? 11 : 11.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
