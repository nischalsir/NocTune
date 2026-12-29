// The coloured pages of albums, playlists and mixes in Mornye's glass style
// (lib/widgets/mornye_artist_header.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: its own palette
// and theme, and only the pages of collections.

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/cover_accent.dart';
import '../theme/noc_palette.dart';
import '../theme/noc_theme.dart';

/// Gives the page in [child] a colour of its own, a muted tone of [cover],
/// with white words and buttons on it in both of the app's themes.
class CoverSurface extends StatefulWidget {
  const CoverSurface({super.key, required this.cover, required this.child});

  /// The cover's file or address. The page is grey until its colour has been
  /// read, and stays so without one.
  final String? cover;
  final Widget child;

  // Covers seen this session have their colour at once.
  static final _tones = <String, Color>{};
  static final _reading = <String, Future<void>>{};
  static const _maxTones = 512;

  /// Reads the colour of [cover] ahead of the page that will need it.
  static Future<void> warm(String? cover) {
    if (cover == null || cover.isEmpty || _tones.containsKey(cover)) {
      return Future.value();
    }
    return _reading.putIfAbsent(cover, () async {
      final tone = await averageColor(
        cover.startsWith('http')
            ? NetworkImage(cover)
            : FileImage(File(cover)) as ImageProvider,
      );
      unawaited(_reading.remove(cover));
      if (tone == null) return;
      if (_tones.length >= _maxTones) _tones.remove(_tones.keys.first);
      _tones[cover] = tone;
    });
  }

  /// The colour of the page of a cover that is [tone] on the whole.
  static Color surfaceOf(Color tone) {
    final dominant = HSLColor.fromColor(tone);
    return dominant
        .withSaturation((dominant.saturation * 0.45).clamp(0.0, 0.22))
        .withLightness(0.24 + dominant.lightness * 0.20)
        .toColor();
  }

  @override
  State<CoverSurface> createState() => _CoverSurfaceState();
}

class _CoverSurfaceState extends State<CoverSurface> {
  Color? _themeFor;
  late ThemeData _theme;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(CoverSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cover != widget.cover) _read();
  }

  Future<void> _read() async {
    final cover = widget.cover;
    if (cover == null || CoverSurface._tones.containsKey(cover)) return;
    await CoverSurface.warm(cover);
    if (mounted && cover == widget.cover) setState(() {});
  }

  static ThemeData _themeOf(Color surface) {
    Color lighter(double by) =>
        Color.alphaBlend(Colors.white.withValues(alpha: by), surface);
    return buildNocTheme(
      Brightness.dark,
      NocAccent.silver,
      page: NocPalette(
        background: surface,
        glass: const Color(0x1FFFFFFF),
        glassSolid: lighter(0.08),
        glassChrome: surface.withValues(alpha: 0.77),
        glassBorder: const Color(0x1FFFFFFF),
        accent: Colors.white,
        onAccent: Colors.black,
        textPrimary: Colors.white,
        textSecondary: Colors.white70,
        textTertiary: Colors.white60,
        coolBlue: Colors.white70,
        scrim: const Color(0xB3000000),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final surface = CoverSurface.surfaceOf(
      CoverSurface._tones[widget.cover] ?? Colors.grey,
    );
    if (surface != _themeFor) {
      _themeFor = surface;
      _theme = _themeOf(surface);
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
        systemNavigationBarContrastEnforced: false,
      ),
      child: Theme(data: _theme, child: widget.child),
    );
  }
}
