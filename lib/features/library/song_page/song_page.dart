// From Mornye (lib/screens/track_metadata_page.dart and
// lib/screens/track_metadata_cards.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// its own songs, tags, lyrics, player and menu, and only a phone's forms.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' show ImageDescriptor, ImmutableBuffer;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../app/providers.dart' hide playbackPositionProvider;
import '../../../core/audio_format.dart';
import '../../../core/format.dart';
import '../../../core/tags/tag_editor.dart';
import '../../../core/tr.dart';
import '../../../data/models/track.dart';
import '../../../data/repositories/library_repository.dart';
import '../../../third_party/mornye/lyrics/lyric_model.dart' show LyricLine;
import '../../../third_party/mornye/material/app_icon_button.dart';
import '../../../third_party/mornye/material/collection_hero.dart';
import '../../../third_party/mornye/material/collection_tint.dart';
import '../../../third_party/mornye/material/hero_buttons.dart';
import '../../../third_party/mornye/material/hero_scope.dart'
    show collectionMarginOf;
import '../../../third_party/mornye/material/look_icon.dart';
import '../../../third_party/mornye/material/material_layer.dart'
    hide playbackPositionProvider;
import '../../../third_party/mornye/material/material_popups.dart';
import '../../../third_party/mornye/material/steady_page_route.dart';
import '../../../third_party/mornye/material/step_swap.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../extensions/extension_controller.dart';
import '../../lyrics/lyrics.dart' show parseLyrics;
import '../../lyrics/lyrics_source.dart';
import '../../lyrics/shown_lyrics.dart';
import '../../playback/analysis/audio_analysis.dart';
import '../../playback/playing_track_menu.dart' show openGroupOf;
import '../../settings/storage.dart' show formatBytes;
import '../collection_actions.dart';
import '../cover_file.dart';
import '../cover_viewer.dart';
import '../delete_track.dart';
import '../material_library_cells.dart' show LibraryPicture;
import '../playlist_dialogs.dart';
import '../re_enrich.dart';
import '../share.dart';
import '../song_files.dart';
import '../song_info_sheet.dart';
import '../song_tools.dart';
import '../track_menu.dart' show queueTrack;
import 'fact_run.dart';
import 'fact_tile.dart';
import 'retail_barcode.dart';
import 'song_pager.dart';
import 'song_sound.dart';
import 'song_sound_check.dart';
import 'song_verdict.dart';
import 'song_words.dart';

/// Opens the page of [track], with the songs [among] which it stands a swipe
/// away. [onLeave] closes what lies over the tabs before a page there opens.
void openSongPage(
  BuildContext context,
  Track track, {
  List<Track>? among,
  VoidCallback? onLeave,
}) {
  final at = among?.indexWhere((song) => song.id == track.id) ?? -1;
  unawaited(
    Navigator.of(context).push(
      SteadyPageRoute<void>(
        builder: (_) => SongPage(
          songs: at < 0 ? [track] : among!,
          index: at < 0 ? 0 : at,
          onLeave: onLeave,
        ),
      ),
    ),
  );
}

/// A song's words as they are written, and where they were found.
typedef _Words = ({String text, LyricsOrigin origin});

/// The words a library song has on this phone. Nothing is looked up online
/// for a page that only shows a song.
final _songWordsProvider = FutureProvider.autoDispose.family<_Words?, int>((
  ref,
  id,
) async {
  final songs = await ref.watch(tracksByIdsProvider('$id').future);
  final path = songs.firstOrNull?.uri;
  if (path == null) return null;
  bool holds(String? text) => text != null && parseLyrics(text) != null;
  final imported = await ref
      .watch(libraryRepositoryProvider)
      .importedLyrics(id);
  if (holds(imported)) return (text: imported!, origin: LyricsOrigin.imported);
  if (path.contains('://')) return null;
  final found = await _readLyrics(path);
  return holds(found.sidecar)
      ? (text: found.sidecar!, origin: LyricsOrigin.sidecar)
      : holds(found.embedded)
      ? (text: found.embedded!, origin: LyricsOrigin.embedded)
      : null;
});

/// On its own, as the other isolate gets all that a closure's scope holds.
Future<({String? embedded, String? sidecar})> _readLyrics(String path) =>
    Isolate.run(() => readLyricsFromFiles(path));

/// What a song's file says beyond what the library knows.
class _FileFacts {
  const _FileFacts({
    this.tags = const {},
    this.tracks,
    this.discs,
    this.cover,
    this.gone = false,
  });

  /// Reads the file at [path]. Does blocking file work.
  factory _FileFacts.read(String path) {
    final totals = readAlbumTotals(path);
    return _FileFacts(
      tags: readTagFields(path),
      tracks: totals.tracks,
      discs: totals.discs,
    );
  }

  static Future<_FileFacts> load(String path) =>
      Isolate.run(() => _FileFacts.read(path));

  final Map<TagField, String> tags;

  /// How many tracks and discs its album has.
  final int? tracks, discs;

  /// The size of its cover, which is read last.
  final Size? cover;

  /// Whether there is no such file any more.
  final bool gone;

  _FileFacts withCover(Size cover) =>
      _FileFacts(tags: tags, tracks: tracks, discs: discs, cover: cover);
}

/// A fact's name and its value, as they are copied.
typedef _Fact = (String label, String value);

/// What the sheet with all the words shows of the page under it.
typedef _WordsView = ({
  SongLyrics lyrics,
  String? source,
  WordsTools tools,
  ValueChanged<LyricLine>? onLine,
});

/// A song's page with the large cover of the collection pages: its sound, its
/// words, what it is and its file.
class SongPage extends ConsumerStatefulWidget {
  const SongPage({
    super.key,
    required this.songs,
    this.index = 0,
    this.onLeave,
  });

  /// The songs a swipe turns through.
  final List<Track> songs;
  final int index;
  final VoidCallback? onLeave;

  @override
  ConsumerState<SongPage> createState() => _SongPageState();
}

class _SongPageState extends ConsumerState<SongPage>
    with TickerProviderStateMixin {
  static const _margin = 16.0;
  static const _twoColumnsFrom = 640.0;

  late final _songs = [...widget.songs];
  late int _place = widget.index;
  int _step = 0;

  late final _pull = SongPull(vsync: this, turn: _turn);
  late final _check = SongSoundCheck(ref.read(audioAnalysisServiceProvider));
  final _sheet = ValueNotifier<_WordsView?>(null);

  /// Whether the page's way in is over. What takes a while waits for it.
  bool _entered = false;
  Animation<double>? _entrance;

  _FileFacts? _facts;
  SongLyrics? _lyrics;
  String? _readFrom;

  /// The song whose words are being looked for, and the one with none.
  int? _lookingFor;
  int? _withoutWords;

  /// The song whose details are being looked up, and the one they came for.
  int? _finding;
  int? _found;

  Track get _track => _songs[_place];
  bool get _gone => _facts?.gone ?? false;
  bool get _inLibrary => _track.id != 0;
  bool get _canChange => !_gone && SongFiles.canChange(_track);

  @override
  void initState() {
    super.initState();
    _check.open(_track, ready: false);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_entered || _entrance != null) return;
    final entrance = ModalRoute.of(context)?.animation;
    if (entrance == null || entrance.isCompleted) {
      _entered = true;
      unawaited(_readFile());
    } else {
      _entrance = entrance..addStatusListener(_entering);
    }
  }

  void _entering(AnimationStatus status) {
    if (!status.isCompleted) return;
    _entrance?.removeStatusListener(_entering);
    setState(() => _entered = true);
    unawaited(_readFile());
  }

  @override
  void dispose() {
    _entrance?.removeStatusListener(_entering);
    _pull.dispose();
    _check.dispose();
    _sheet.dispose();
    super.dispose();
  }

  /// Reads what only the file knows: all of its tags, and its cover's size.
  Future<void> _readFile() async {
    final track = _track;
    final path = track.uri;
    bool isStale() => !mounted || _track.uri != path;
    var facts = const _FileFacts();
    if (!path.contains('://')) {
      try {
        facts = await _FileFacts.load(path);
      } on Object {
        // The library's own facts are shown for a file with unreadable tags.
        facts = _FileFacts(gone: !File(path).existsSync());
      }
    }
    if (isStale()) return;
    setState(() => _facts = facts);
    _check.open(facts.gone ? null : _track);
    if (facts.gone || track.artPath == null) return;
    final cover = await _coverSize(track);
    if (cover == null || isStale()) return;
    setState(() => _facts = facts.withCover(cover));
  }

  static Future<Size?> _coverSize(Track track) async {
    try {
      final bytes = await loadFullCover(
        cover: track.artPath,
        songFile: track.uri,
      );
      if (bytes == null) return null;
      final buffer = await ImmutableBuffer.fromUint8List(bytes);
      final picture = await ImageDescriptor.encoded(buffer);
      final size = Size(picture.width.toDouble(), picture.height.toDouble());
      picture.dispose();
      buffer.dispose();
      return size;
    } on Object {
      return null; // Not a picture this phone can read.
    }
  }

  bool _turn(int step, {required bool ask}) {
    final next = _place + step;
    if (next < 0 || next >= _songs.length) return false;
    if (ask) return true;
    setState(() {
      _place = next;
      _step = step;
      _facts = null;
    });
    _check.open(_track, ready: false);
    unawaited(_readFile());
    return true;
  }

  /// Takes over the song as the library has it now.
  void _follow(List<Track> now) {
    final fresh = now.firstOrNull;
    if (fresh == null) {
      // The song was deleted, and its page goes with it.
      final route = ModalRoute.of(context);
      if (route == null || !route.isActive) return;
      route.isCurrent
          ? Navigator.of(context).pop()
          : Navigator.of(context).removeRoute(route);
      return;
    }
    final before = _track;
    final changed =
        fresh.sizeBytes != before.sizeBytes ||
        fresh.dateModified != before.dateModified ||
        fresh.artPath != before.artPath;
    setState(() => _songs[_place] = fresh);
    if (changed && _entered) unawaited(_readFile());
  }

  @override
  Widget build(BuildContext context) {
    final track = _track;
    if (_inLibrary) {
      ref.listen(tracksByIdsProvider('${track.id}'), (_, next) {
        if (next.value case final now? when !next.isLoading) _follow(now);
      });
    }
    final words = _readWords();
    final current = _isCurrent();
    final playing =
        current &&
        ref.watch(
          playbackStateProvider.select(
            (state) => state.value?.playing ?? false,
          ),
        );

    Widget page = CollectionTint(
      source: track.artPath,
      child: SungLineFollower(
        lyrics: _lyrics,
        trackId: track.id,
        plays: playing,
        // Under the tint, so that every part is in the page's own colours.
        builder: (context, sung) => Scaffold(
          backgroundColor: Colors.transparent,
          body: CustomScrollView(
            slivers: [
              _header(context, current: current, playing: playing),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  _side(context),
                  14,
                  _side(context),
                  32 + MediaQuery.paddingOf(context).bottom,
                ),
                sliver: SliverToBoxAdapter(
                  child: _sections(context, sung, words, playing: playing),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (_songs.length > 1) page = SongPullArea(pull: _pull, child: page);
    return SongTurn(
      step: MediaQuery.disableAnimationsOf(context) ? 0 : _step,
      child: page,
    );
  }

  static double _side(BuildContext context) =>
      collectionFormOf(context) == CollectionForm.side
      ? collectionMarginOf(context)
      : _margin;

  /// Whether the player is on the page's song.
  bool _isCurrent() => _inLibrary
      ? ref.watch(currentTrackIdProvider.select((id) => id == _track.id))
      : ref.watch(
          currentTrackProvider.select(
            (current) => current.value?.uri == _track.uri,
          ),
        );

  // The cover, the names and the bar.

  Widget _header(
    BuildContext context, {
    required bool current,
    required bool playing,
  }) {
    final track = _track;
    final album = track.album?.trim() ?? '';
    return CollectionHero(
      kind: HeroPictureKind.cover,
      title: track.title,
      titleBuilder: (context, style, lines) => PulledWords(
        pull: _pull,
        child: StepSwap(
          value: track.title,
          step: SongTurn.of(context),
          child: Text(
            track.title,
            maxLines: lines,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
      ),
      subtitle: PulledWords(
        pull: _pull,
        child: _HeaderLink(
          track.displayArtist,
          style: SongTextStyles.value(context)
              .copyWith(fontSize: 17, height: 25 / 17),
          onTap: _opens(TrackGroup.artist),
        ),
      ),
      meta: album.isEmpty
          ? null
          : PulledWords(
              pull: _pull,
              child: _HeaderLink(
                album,
                style: SongTextStyles.label(context).copyWith(
                  fontSize: 15,
                  height: 22 / 15,
                  fontWeight: FontWeight.w500,
                ),
                onTap: _opens(TrackGroup.album),
              ),
            ),
      picture: _cover,
      actions: Builder(
        builder: (context) => HeroScope.placeOf(context) == HeroPlace.corner
            ? _mainButton(current: current, playing: playing)
            : HeroActionRow(
                children: [
                  if (!_gone)
                    HeroRowButton(
                      icon: Icons.playlist_add,
                      label: tr('Add to queue'),
                      onPressed: () =>
                          queueTrack(context, ref, _track, playNext: false),
                    ),
                  if (_canChange)
                    HeroRowButton(
                      icon: Icons.edit_outlined,
                      label: tr('Edit song info'),
                      onPressed: () => editSongInfo(this.context, ref, _track),
                    ),
                ],
              ),
      ),
      barActions: [
        Builder(
          builder: (button) => AppIconButton(
            icon: const LookIcon(Icons.more_vert),
            tooltip: tr('Options'),
            onPressed: () => _showMenu(button),
          ),
        ),
      ],
    );
  }

  Widget _mainButton({required bool current, required bool playing}) {
    final handler = ref.read(audioHandlerProvider);
    return HeroMainButton(
      icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
      label: playing ? tr('Pause') : tr('Play'),
      playing: playing,
      rollWith: _pull.offset,
      roll: () => _pull.roll,
      onPressed: _gone
          ? null
          : !current
          ? () => handler.playTracks(_songs, initialIndex: _place)
          : playing
          ? handler.pause
          : handler.play,
    );
  }

  /// Opens the song's album or artist in the tabs.
  VoidCallback? _opens(TrackGroup group) {
    final open = openGroupOf(ref, _track, group);
    if (open == null) return null;
    return () {
      final root = Navigator.of(context, rootNavigator: true);
      if (identical(Navigator.of(context), root)) {
        root.popUntil((route) => route.isFirst);
      }
      widget.onLeave?.call();
      open();
    };
  }

  Widget _cover(BuildContext context, double side) {
    final track = _track;
    return CoverViewerTap(
      cover: track.artPath,
      songFile: _gone ? null : track.uri,
      title: track.title,
      artist: track.artist,
      radius: 0,
      child: SizedBox.square(
        dimension: side,
        child: SongCovers(
          pull: _pull,
          index: _place,
          length: _songs.length,
          side: side,
          // The neighbours' covers wait for the page's way in.
          beside: _entered,
          coverAt: (context, index) => _SongCover(
            source: _songs[index].artPath,
            gone: index == _place && _gone,
          ),
        ),
      ),
    );
  }

  // The sections.

  Widget _sections(
    BuildContext context,
    ValueListenable<SungLine?> sung,
    AsyncValue<_Words?> words, {
    required bool playing,
  }) {
    // Large type needs the whole line for a fact.
    final tiles = MediaQuery.textScalerOf(context).scale(16) > 25 ? 1 : 2;
    final all = <_Fact>[
      (tr('Title'), _track.title),
      (tr('Artist'), _track.displayArtist),
    ];
    final actions = _actions(all);
    final warning = _gone ? _warning(context) : null;
    final sound = SongSoundSection(
      check: _check,
      facts: _soundFacts(),
      actions: actions,
      playing: playing,
      gone: _gone,
      columns: tiles,
    );
    final about = _about(context, tiles, actions, all, playing: playing);
    final file = _file(context, tiles, actions, all);
    final lyrics = SongWordsSection(
      lyrics: _lyrics,
      sung: sung,
      notice: _notice(words),
      source: _sourceOf(words.value),
      tools: _wordsTools(words.value),
      onOpen: (from) => _openWords(from, sung, words.value),
    );
    _tellSheet(words.value);

    Widget column(List<Widget> sections) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, section) in sections.indexed) ...[
          if (index > 0) const SizedBox(height: 24),
          section,
        ],
      ],
    );
    if (collectionFormOf(context) == CollectionForm.side &&
        MediaQuery.widthOf(context) >= _twoColumnsFrom) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 24,
        children: [
          Expanded(child: column([?warning, sound, file])),
          Expanded(child: column([lyrics, ?about])),
        ],
      );
    }
    return column([?warning, sound, lyrics, ?about, file]);
  }

  static Widget _section(
    String title,
    List<FactCell> cells,
    int tiles, {
    List<Widget>? tools,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SongSectionHeading(title, tools: tools),
      FactRun(cells: cells, columns: tiles),
    ],
  );

  FactActions _actions(List<_Fact> all) => FactActions(
    copy: (value) => unawaited(Clipboard.setData(ClipboardData(text: value))),
    menu: (label, value, _) => unawaited(_askHowToCopy((label, value), all)),
  );

  Future<void> _askHowToCopy(_Fact fact, List<_Fact> all) async {
    final (label, value) = fact;
    final text = await showMaterialSheet<String>(
      context,
      builder: (sheet) {
        Widget row(IconData icon, String title, String text) => SettingsItem(
          icon: icon,
          title: title,
          showChevron: false,
          onTap: () => Navigator.pop(sheet, text),
        );
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: Theme.of(sheet).textTheme.titleLarge),
                      Text(
                        value,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: SongTextStyles.label(sheet),
                      ),
                    ],
                  ),
                ),
                SettingsGroup(
                  children: [
                    row(Icons.content_copy_rounded, tr('Copy value'), value),
                    row(
                      Icons.label_outline_rounded,
                      tr('Copy field and value'),
                      '$label: $value',
                    ),
                    row(
                      Icons.copy_all_rounded,
                      tr('Copy all metadata'),
                      _inWords(all),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    if (text != null) _copy(text);
  }

  static String _inWords(List<_Fact> facts) =>
      facts.map((fact) => '${fact.$1}: ${fact.$2}').join('\n');

  void _copy(String text) {
    unawaited(Clipboard.setData(ClipboardData(text: text)));
    if (mounted) {
      tellAbout(ScaffoldMessenger.of(context), tr('Copied to clipboard'));
    }
  }

  /// Says why the song cannot play while its file is not there.
  Widget _warning(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FactRun(
      cells: [
        FactCell(
          'gone',
          FactTile(
            value: tr('The file is no longer here'),
            label: tr('It was moved or deleted.'),
            leading: LookIcon(Icons.link_off_rounded, color: scheme.error),
            // At full strength the dark theme's container outshines the cover.
            color: scheme.brightness == Brightness.dark
                ? Color.alphaBlend(
                    scheme.errorContainer.withValues(alpha: 0.45),
                    scheme.surfaceContainer,
                  )
                : scheme.errorContainer,
            ink: scheme.onErrorContainer,
          ),
          wide: true,
        ),
      ],
      columns: 1,
    );
  }

  SongSoundFacts _soundFacts() {
    final track = _track;
    final format = codecLabel(track.codec);
    final lossy = !isLossless(track.codec);
    final depth = track.bitDepth ?? 0;
    final rate = track.sampleRate ?? 0;
    final length = track.duration > Duration.zero
        ? formatDuration(track.duration)
        : null;
    final frequency = rate > 0 ? SongVerdict.frequency(rate.toDouble()) : null;
    final bits = !lossy && depth > 0 ? '$depth-bit' : null;
    final speed = (track.bitrate ?? 0) > 0
        ? bitrateLabel(track.bitrate!)
        : null;
    final title = bits != null
        ? [bits, ?frequency].join(', ')
        : lossy && speed != null
        ? speed
        : format;
    List<(String, String)> tags(List<(String, TagField)> fields) => [
      for (final (label, field) in fields)
        if (_tag(field) case final value?) (label, value),
    ];
    return SongSoundFacts(
      title: title,
      details: [
        if (title != format) format,
        if (bits != null) ?speed else if (title == speed) ?frequency,
        ?length,
      ].join(', '),
      format: format,
      length: length,
      kiloHertz: rate > 0 ? rate / 1000 : 44.1,
      lossy: lossy,
      track: track,
      gains: tags([
        (tr('ReplayGain Track Gain'), TagField.trackGain),
        (tr('ReplayGain Album Gain'), TagField.albumGain),
      ]),
      peaks: tags([
        (tr('ReplayGain Track Peak'), TagField.trackPeak),
        (tr('ReplayGain Album Peak'), TagField.albumPeak),
      ]),
    );
  }

  /// What the file says for [field], or null where it says nothing.
  String? _tag(TagField field) {
    final value = _facts?.tags[field]?.trim();
    return value == null || value.isEmpty ? null : value;
  }

  String? get _date => _tag(TagField.year) ?? _track.year?.toString();
  String? get _genre => _tag(TagField.genre) ?? _track.genre;

  Widget? _about(
    BuildContext context,
    int tiles,
    FactActions actions,
    List<_Fact> all, {
    required bool playing,
  }) {
    final track = _track;
    final album = track.album?.trim() ?? '';
    final number = track.trackNumber ?? 0;
    final total = _facts?.tracks ?? 0;
    final disc = track.discNumber ?? 0;
    final discs = _facts?.discs ?? 0;
    final artist = track.albumArtist?.trim();
    final date = _date;
    final tempo = double.tryParse(_tag(TagField.bpm) ?? '')?.round() ?? 0;
    FactCell? fact(
      Object id,
      String label,
      String? value, {
      String? copied,
      bool wide = false,
      Widget? trailing,
    }) {
      if (value == null || value.isEmpty) return null;
      all.add((label, copied ?? value));
      return actions.cell(
        id,
        label,
        value,
        copied: copied,
        wide: wide,
        trailing: trailing,
      );
    }

    if (album.isNotEmpty) all.add((tr('Album'), album));
    if (number > 0) all.add((tr('Track number'), '$number'));
    final cells = [
      if (album.isNotEmpty)
        FactCell(
          'album',
          FactTile(
            value: album,
            label: number > 0 && total >= number
                ? tr('Song {number} of {total}', {
                    'number': number,
                    'total': total,
                  })
                : number > 0
                ? tr('Song {number}', {'number': number})
                : tr('Album'),
            trailing: TrackDial.shows(number, total)
                ? TrackDial(number: number, total: total)
                : null,
            onTap: _opens(TrackGroup.album),
            onMenu: (position) => actions.menu(tr('Album'), album, position),
          ),
          wide: true,
        ),
      if (artist != track.artist?.trim())
        ?fact('album-artist', tr('Album artist'), artist),
      // The only disc of an album goes without saying.
      if (disc > 1 || disc > 0 && discs > 1)
        ?fact(
          'disc',
          tr('Disc number'),
          discs >= disc
              ? tr('{number} of {total}', {'number': disc, 'total': discs})
              : '$disc',
        ),
      if (date != null)
        ?fact('released', tr('Release date'), _longDate(date), copied: date),
      ?fact('genre', tr('Genre'), _genre),
      ?fact('mood', tr('Mood'), _tag(TagField.mood)),
      if (tempo > 0)
        ?fact(
          'tempo',
          tr('Tempo'),
          '$tempo ${tr('BPM')}',
          copied: '$tempo',
          trailing: TempoDot(bpm: tempo, beats: playing),
        ),
      ?fact('composer', tr('Composer'), _tag(TagField.composer)),
      ?fact('label', tr('Label'), _tag(TagField.label)),
      ?fact('copyright', tr('Copyright'), _tag(TagField.copyright)),
      ?fact('comment', tr('Comment'), _tag(TagField.comment), wide: true),
      ?_missing(context),
    ];
    if (cells.isEmpty) return null;
    return _section(
      tr('About'),
      cells,
      tiles,
      tools: [
        SongRoundTool(
          icon: Icons.copy_all_rounded,
          label: tr('Copy all metadata'),
          // By then the file's own facts are in the list too.
          onPressed: () => _copy(_inWords(all)),
        ),
      ],
    );
  }

  /// `March 5, 2021` for `2021-03-05`; a date of another form as it is.
  static String _longDate(String date) {
    final parts = RegExp(r'^(\d{4})-(\d{2})(?:-(\d{2}))?(?:$|T)')
        .firstMatch(date);
    if (parts == null) return date;
    final [year, month, day] = [
      for (var i = 1; i <= 3; i++) int.parse(parts[i] ?? '0'),
    ];
    if (month < 1 || month > 12) return date;
    final when = DateTime(year, month, math.max(1, day));
    return day > 0
        ? DateFormat.yMMMMd(dateLanguage).format(when)
        : DateFormat.yMMMM(dateLanguage).format(when);
  }

  List<String> _missingDetails() => [
    if (_date == null) tr('Release date'),
    if (_genre == null) tr('Genre'),
    if (_tag(TagField.label) == null) tr('Label'),
  ];

  /// Offers to look up what the file does not say. One gap is common, so it
  /// takes two.
  FactCell? _missing(BuildContext context) {
    final found = _found == _track.id;
    final missing = _missingDetails();
    if (!found &&
        (!_canChange || (_facts?.tags.isEmpty ?? true) || missing.length < 2)) {
      return null;
    }
    final finding = _finding == _track.id;
    final scheme = Theme.of(context).colorScheme;
    return FactCell(
      'missing',
      FactTile(
        value: found
            ? tr('The details were added')
            : tr('Missing: {details}', {'details': missing.join(', ')}),
        label: '',
        details: const SizedBox.shrink(),
        color: scheme.secondaryContainer,
        ink: scheme.onSecondaryContainer,
        trailing: found
            ? null
            : SongPill(
                label: finding ? tr('Looking…') : tr('Find them'),
                onPressed: finding ? null : _findDetails,
              ),
      ),
      wide: true,
    );
  }

  Future<void> _findDetails() async {
    final track = _track;
    setState(() => _finding = track.id);
    await reEnrichSongs(context, ref, [track]);
    if (!mounted) return;
    final [...now] = await ref.read(libraryRepositoryProvider).tracksByIds([
      track.id,
    ]);
    if (!mounted) return;
    setState(() {
      _finding = null;
      if (now case [final now]
          when now.year != track.year || now.genre != track.genre) {
        _found = track.id;
      }
    });
  }

  Widget _file(
    BuildContext context,
    int tiles,
    FactActions actions,
    List<_Fact> all,
  ) {
    final track = _track;
    final scheme = Theme.of(context).colorScheme;
    final (:name, :folders) = _pathParts(track);
    final upc = _tag(TagField.upc);
    final barcode = upc == null ? null : encodeRetailBarcode(upc);
    const plateInk = Color(0xff17171c);
    FactCell fact(Object id, String label, String value) {
      all.add((label, value));
      return actions.cell(id, label, value);
    }

    all.add((tr('Location'), track.uri));
    return _section(tr('File'), [
      FactCell(
        'path',
        FactTile(
          label: tr('Location'),
          value: name,
          leading: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: FactTile.hoverFill(context),
              borderRadius: BorderRadius.circular(14),
            ),
            alignment: Alignment.center,
            child: LookIcon(
              Icons.folder_rounded,
              size: 22,
              color: scheme.primary,
            ),
          ),
          details: folders.isEmpty ? null : _PathCrumbs(folders),
          onCopy: () => _copy(track.uri),
          onMenu: (position) =>
              actions.menu(tr('Location'), track.uri, position),
        ),
        wide: true,
      ),
      if (track.sizeBytes > 0)
        fact('size', tr('File size'), formatBytes(track.sizeBytes)),
      if (_inLibrary) ...[
        fact(
          'added',
          tr('Added'),
          DateFormat.yMMMd(dateLanguage).format(track.dateAdded),
        ),
        fact(
          'played',
          tr('Played'),
          tr('{count, plural, =1{1 time} other{{count} times}}', {
            'count': track.playCount,
          }),
        ),
      ],
      if (_facts?.cover case final cover?)
        fact(
          'cover',
          tr('Cover resolution'),
          '${cover.width.round()} × ${cover.height.round()} px',
        ),
      if (_tag(TagField.isrc) case final isrc?) fact('isrc', 'ISRC', isrc),
      if (barcode != null)
        FactCell(
          'barcode',
          FactTile(
            label: tr('UPC / Barcode'),
            above: RetailBarcodeBars(barcode, height: 58),
            color: const Color(0xfffdfcff),
            ink: plateInk,
            details: Row(
              spacing: 12,
              children: [
                Expanded(
                  child: Text(
                    tr('UPC / Barcode'),
                    style: SongTextStyles.label(context)
                        .copyWith(color: plateInk.withValues(alpha: 0.75)),
                  ),
                ),
                Text(
                  barcode.value,
                  style: SongTextStyles.label(context).copyWith(
                    color: plateInk,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.6,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            onCopy: () => _copy(barcode.value),
            onMenu: (position) =>
                actions.menu(tr('UPC / Barcode'), barcode.value, position),
          ),
          wide: true,
        )
      else if (upc != null)
        fact('barcode', tr('UPC / Barcode'), upc),
    ], tiles);
  }

  /// The file's name and the folders it lies in, as people know them.
  static ({String name, List<String> folders}) _pathParts(Track track) {
    final parts = track.uri
        .split(RegExp(r'[\\/]+'))
        .where((part) => part.isNotEmpty)
        .toList();
    if (parts.length < 2 || track.uri.contains('://')) {
      return (name: track.fileName, folders: const []);
    }
    final name = parts.removeLast();
    const phone = ['storage', 'emulated', '0'];
    if (parts.length > phone.length &&
        listEquals(parts.sublist(0, phone.length), phone)) {
      parts.removeRange(0, phone.length);
    }
    const most = 5;
    return (
      name: name,
      folders: parts.length > most
          ? ['…', ...parts.skip(parts.length - most + 1)]
          : parts,
    );
  }

  // The words.

  /// Watches the song's words, and keeps what is drawn while they are the
  /// same.
  AsyncValue<_Words?> _readWords() {
    if (_inLibrary) {
      final words = ref.watch(_songWordsProvider(_track.id));
      final text = words.value?.text;
      if (text != _readFrom) {
        _readFrom = text;
        final parsed = text == null ? null : parseLyrics(text);
        _lyrics = parsed == null ? null : SongLyrics.of(parsed);
      }
      return words;
    }
    // A song from the internet has the words the player found for it.
    return ref.watch(lyricsProvider(lyricsKeyOf(_track))).whenData((found) {
      final text = found?.lyrics.lines.map((line) => line.text).join('\n');
      if (text != _readFrom) {
        _readFrom = text;
        _lyrics = found == null ? null : SongLyrics.of(found.lyrics);
      }
      return found == null ? null : (text: text!, origin: found.origin);
    });
  }

  /// Where the words are from, in plain words for the file itself.
  static String? _sourceOf(_Words? words) =>
      words?.origin == LyricsOrigin.embedded
      ? tr('In the file')
      : words?.origin.label;

  bool get _looking => _lookingFor == _track.id;
  bool get _canLook =>
      _inLibrary && ref.read(extensionChannelProvider).isSupported;

  WordsNotice? _notice(AsyncValue<_Words?> words) {
    if (_lyrics != null || words.isLoading && !words.hasValue) return null;
    final onAction = _looking ? null : _look;
    if (_withoutWords == _track.id && !_looking) {
      return WordsNotice(
        tr('No lyrics'),
        hint: tr('Nothing was found online for this song.'),
        action: tr('Retry'),
        onAction: onAction,
      );
    }
    return WordsNotice(
      _gone
          ? tr('The lyrics were in the file')
          : _inLibrary
          ? tr('No lyrics found in this file')
          : tr('No lyrics'),
      hint: _canLook ? tr('NocTune can look for them online.') : null,
      action: !_canLook
          ? null
          : _looking
          ? tr('Looking…')
          : tr('Look online'),
      onAction: onAction,
    );
  }

  WordsTools _wordsTools(_Words? words) {
    final saved =
        words != null &&
        (words.origin == LyricsOrigin.embedded ||
            words.text.trim() == _tag(TagField.lyrics));
    return WordsTools(
      onCopy: () => _copy(
        _lyrics?.lines.map((line) => line.text).join('\n').trim() ?? '',
      ),
      onSave: !saved && words != null && _canChange
          ? () => _saveWords(words.text)
          : null,
      saved: saved,
      onLook: _looking || !_canLook ? null : _look,
      looking: _looking,
    );
  }

  /// Looks for the words online, and keeps them for the song.
  Future<void> _look() async {
    final track = _track;
    if (_looking) return;
    setState(() => _lookingFor = track.id);
    final messenger = ScaffoldMessenger.of(context);
    final repository = ref.read(libraryRepositoryProvider);
    final text = await ref
        .read(extensionChannelProvider)
        .fetchLyrics(
          title: track.title,
          artist: track.artist ?? '',
          album: track.album ?? '',
          duration: track.duration,
        );
    final found = text != null && parseLyrics(text) != null;
    if (found) await repository.setImportedLyrics(track.id, text);
    if (!mounted) return;
    if (found) {
      ref
        ..invalidate(_songWordsProvider(track.id))
        ..invalidate(lyricsProvider(lyricsKeyOf(track)));
    } else if (_lyrics != null) {
      tellAbout(messenger, tr('Nothing was found online for this song.'));
    }
    setState(() {
      _withoutWords = found ? null : track.id;
      if (_lookingFor == track.id) _lookingFor = null;
    });
  }

  /// Writes the words into the song's own file.
  Future<void> _saveWords(String text) async {
    final track = _track;
    final messenger = ScaffoldMessenger.of(context);
    final files = ref.read(songFilesProvider);
    if (!await mayChangeSongs(messenger, files, [track])) return;
    try {
      await files.change(track, TagEdit(fields: {TagField.lyrics: text}));
      tellAbout(messenger, tr('Song info saved'));
    } on SongFileException catch (error) {
      tellAbout(messenger, error.message);
    }
  }

  /// Plays the song from [line] on.
  Future<void> _playFrom(LyricLine line) async {
    final handler = ref.read(audioHandlerProvider);
    final track = _track;
    final early = ref.read(lyricsTimingProvider(track.id));
    if (track.id != ref.read(currentTrackIdProvider)) {
      await handler.playTracks(_songs, initialIndex: _place);
    } else if (!handler.playbackState.value.playing) {
      unawaited(handler.play());
    }
    final at = line.time - Duration(milliseconds: early);
    await handler.seek(at < Duration.zero ? Duration.zero : at);
  }

  _WordsView? _wordsView(_Words? words) => switch (_lyrics) {
    final lyrics? => (
      lyrics: lyrics,
      source: _sourceOf(words),
      tools: _wordsTools(words),
      onLine: _gone || !_inLibrary ? null : _playFrom,
    ),
    null => null,
  };

  /// Keeps the open sheet with the page: it lies on another route.
  void _tellSheet(_Words? words) {
    if (_sheet.value == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _sheet.value == null) return;
      _sheet.value = _wordsView(words) ?? _sheet.value;
    });
  }

  Future<void> _openWords(
    Rect from,
    ValueListenable<SungLine?> sung,
    _Words? words,
  ) async {
    _sheet.value = _wordsView(words);
    if (_sheet.value == null) return;
    final cover = _track.artPath;
    final title = _track.title;
    await Navigator.of(context, rootNavigator: true).push(
      SongWordsRoute<void>(
        from: from,
        builder: (context) => CollectionTint(
          source: cover,
          child: ValueListenableBuilder(
            valueListenable: _sheet,
            builder: (context, view, _) => view == null
                ? const SizedBox.shrink()
                : SongWordsSheet(
                    from: from,
                    cover: LibraryPicture(cover),
                    title: title,
                    source: view.source,
                    lyrics: view.lyrics,
                    sung: sung,
                    tools: view.tools,
                    onLine: view.onLine,
                  ),
          ),
        ),
      ),
    );
  }

  // The menu.

  void _showMenu(BuildContext button) {
    final track = _track;
    final repository = ref.read(libraryRepositoryProvider);
    final album = _opens(TrackGroup.album);
    final artist = _opens(TrackGroup.artist);
    final groups = [
      [
        if (!_gone) ...[
          libraryAction(
            CupertinoIcons.music_note_list,
            tr('Play next'),
            () => queueTrack(context, ref, track, playNext: true),
          ),
          libraryAction(
            CupertinoIcons.text_badge_plus,
            tr('Add to queue'),
            () => queueTrack(context, ref, track, playNext: false),
          ),
        ],
      ],
      [
        if (_inLibrary) ...[
          libraryAction(
            track.isFavorite
                ? CupertinoIcons.heart_slash
                : CupertinoIcons.heart,
            track.isFavorite
                ? tr('Remove from favourites')
                : tr('Add to favourites'),
            () => repository.setFavorite(track.id, favorite: !track.isFavorite),
          ),
          libraryAction(
            CupertinoIcons.text_badge_plus,
            tr('Add to playlist…'),
            () => showAddToPlaylist(context, ref, track),
          ),
        ],
      ],
      [
        if (album != null)
          libraryAction(
            CupertinoIcons.square_stack,
            tr('Go to album'),
            album,
            detail: track.album,
          ),
        if (artist != null)
          libraryAction(
            CupertinoIcons.music_mic,
            tr('Go to artist'),
            artist,
            detail: track.artist,
          ),
      ],
      [
        if (_canChange) ...[
          libraryAction(
            CupertinoIcons.pencil,
            tr('Edit song info…'),
            () => editSongInfo(context, ref, track),
          ),
          libraryAction(
            CupertinoIcons.search,
            tr('Re-enrich'),
            () => reEnrichSongs(context, ref, [track]),
          ),
        ],
        if (!_gone && AudioAnalysisService.supports(track))
          libraryAction(
            CupertinoIcons.wrench,
            tr('File tools…'),
            () => showSongTools(context, ref, [track]),
          ),
      ],
      [
        if (track.artPath != null)
          libraryAction(
            CupertinoIcons.photo,
            tr('Save Cover Art'),
            () => _saveCover(track),
          ),
        if (_readFrom case final words?)
          libraryAction(
            CupertinoIcons.quote_bubble,
            tr('Save Lyrics (.lrc)'),
            () => _saveLyricsFile(track, words),
          ),
        libraryAction(
          CupertinoIcons.doc_on_doc,
          tr('Copy file path'),
          () => _copy(track.uri),
        ),
        libraryAction(
          CupertinoIcons.doc_on_clipboard,
          tr('Copy track and artist'),
          () => _copy('${track.title} - ${track.displayArtist}'),
        ),
        libraryAction(
          CupertinoIcons.share,
          tr('Share…'),
          () => shareTrack(context, track),
        ),
      ],
      [
        if (_inLibrary)
          libraryAction(
            CupertinoIcons.delete,
            tr('Delete from device'),
            () => deleteTrack(context, ref, track),
            destructive: true,
          ),
      ],
    ];
    unawaited(
      showLibraryMenu(
        button,
        groups: [
          for (final group in groups)
            if (group.isNotEmpty) group,
        ],
      ),
    );
  }

  static String _fileNameOf(Track track) =>
      '${track.displayArtist} - ${track.title}';

  Future<void> _saveCover(Track track) async {
    final messenger = ScaffoldMessenger.of(context);
    final picture = await loadFullCover(
      cover: track.artPath,
      songFile: track.uri,
    );
    if (picture == null) {
      return tellAbout(messenger, tr('The cover did not load.'));
    }
    try {
      if (await savePicture(picture, _fileNameOf(track))) {
        tellAbout(messenger, tr('Cover saved'));
      }
    } on Exception {
      tellAbout(messenger, tr('The file could not be saved.'));
    }
  }

  Future<void> _saveLyricsFile(Track track, String words) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final saved = await FilePicker.saveFile(
        fileName:
            '${safeFileName(_fileNameOf(track), otherwise: 'lyrics')}.lrc',
        bytes: utf8.encode(words),
        mimeType: 'application/octet-stream',
      );
      if (saved != null) tellAbout(messenger, tr('Lyrics saved'));
    } on Exception {
      tellAbout(messenger, tr('The file could not be saved.'));
    }
  }
}

/// A name in the header that opens its page.
class _HeaderLink extends StatelessWidget {
  const _HeaderLink(this.text, {required this.style, required this.onTap});

  final String text;
  final TextStyle style;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      link: onTap != null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: RollingWords(text, maxLines: 1, style: style),
      ),
    ),
  );
}

/// The folders over a file, one after the other.
class _PathCrumbs extends StatelessWidget {
  const _PathCrumbs(this.folders);

  final List<String> folders;

  @override
  Widget build(BuildContext context) {
    final style = SongTextStyles.label(context);
    return Wrap(
      spacing: 5,
      runSpacing: 2,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (index, folder) in folders.indexed) ...[
          if (index > 0)
            LookIcon(
              Icons.chevron_right_rounded,
              size: 14,
              color: style.color?.withValues(alpha: 0.7),
            ),
          Text(folder, style: style),
        ],
      ],
    );
  }
}

/// One song's cover, which loses its colour once the song's file is [gone].
class _SongCover extends StatelessWidget {
  const _SongCover({required this.source, this.gone = false});

  final String? source;
  final bool gone;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: gone ? 1 : 0),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : MotionPace.duration(const Duration(milliseconds: 600)),
    child: LibraryPicture(source),
    builder: (context, drained, child) => drained == 0
        ? child!
        : ColorFiltered(colorFilter: _drain(drained), child: child),
  );

  /// Greys and darkens, by [amount] from 0 to 1.
  static ColorFilter _drain(double amount) {
    final light = 1 - 0.38 * amount;
    double mix(double grey, double own) =>
        (grey * amount + own * (1 - amount)) * light;
    const r = 0.2126, g = 0.7152, b = 0.0722;
    return ColorFilter.matrix([
      ...[mix(r, 1), mix(g, 0), mix(b, 0), 0, 0],
      ...[mix(r, 0), mix(g, 1), mix(b, 0), 0, 0],
      ...[mix(r, 0), mix(g, 0), mix(b, 1), 0, 0],
      ...[0, 0, 0, 1, 0],
    ]);
  }
}
