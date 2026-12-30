// From Mornye (lib/models/app_icon_variant.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder's parent. Changed for NocTune:
// its own icon in other colours, and no holiday one.

import 'dart:ui';

import '../../../core/theme/noc_palette.dart';
import '../../../core/tr.dart';

/// The launcher icons: the moon and its bars in other colours. The ids are
/// shared with Android (`AppIcons.kt`), and `tool/generate_app_icon.dart`
/// writes Android's pictures from these colours.
enum AppIconVariant {
  brand(
    'brand',
    'Red (default)',
    top: Color(0xFF171B2B),
    bottom: Color(0xFF05060A),
    moon: Color(0xFFE9ECF2),
    bars: Color(0xFFE5182B),
  ),
  orange(
    'orange',
    'Orange',
    top: Color(0xFF2E1F12),
    bottom: Color(0xFF0B0704),
    moon: Color(0xFFF4EDE6),
    bars: Color(0xFFFF9230),
  ),
  green(
    'green',
    'Green',
    top: Color(0xFF13291C),
    bottom: Color(0xFF040A06),
    moon: Color(0xFFE8F2EB),
    bars: Color(0xFF30D158),
  ),
  teal(
    'teal',
    'Teal',
    top: Color(0xFF112A30),
    bottom: Color(0xFF040A0B),
    moon: Color(0xFFE6F1F3),
    bars: Color(0xFF40C8E0),
  ),
  blue(
    'blue',
    'Blue',
    top: Color(0xFF13233D),
    bottom: Color(0xFF04070D),
    moon: Color(0xFFE7EDF6),
    bars: Color(0xFF3B8CFF),
  ),
  purple(
    'purple',
    'Purple',
    top: Color(0xFF261A38),
    bottom: Color(0xFF09060E),
    moon: Color(0xFFEFE9F5),
    bars: Color(0xFFBF5AF2),
  ),
  pink(
    'pink',
    'Pink',
    top: Color(0xFF311826),
    bottom: Color(0xFF0C0509),
    moon: Color(0xFFF6E9EF),
    bars: Color(0xFFFF6FA5),
  ),
  ink(
    'ink',
    'Black',
    top: Color(0xFF000000),
    bottom: Color(0xFF000000),
    moon: Color(0xFFE9ECF2),
    bars: Color(0xFF9AA0AD),
  ),

  /// Only ever a pick.
  white(
    'white',
    'White',
    top: Color(0xFFFFFFFF),
    bottom: Color(0xFFE9ECF2),
    moon: Color(0xFF171B2B),
    bars: Color(0xFFE5182B),
  );

  const AppIconVariant(
    this.id,
    this._label, {
    required this.top,
    required this.bottom,
    required this.moon,
    required this.bars,
  });

  final String id;
  final String _label;
  String get label => tr(_label);

  /// The background, from its top left corner to its bottom right one. The
  /// first screen is the colour of [top].
  final Color top;
  final Color bottom;
  final Color moon;

  /// The bars, and the glow in the corner.
  final Color bars;

  /// How strong the glow is: black stays black and white clean.
  double get glow => switch (this) {
    ink => 0,
    white => .1,
    _ => .34,
  };

  /// The app's own icon for an unknown or missing id.
  static AppIconVariant fromId(String? id) => values.firstWhere(
    (icon) => icon.id == id,
    orElse: () => AppIconVariant.brand,
  );

  static AppIconVariant forAccent(NocAccent accent) => switch (accent) {
    NocAccent.red => brand,
    NocAccent.orange => orange,
    NocAccent.green => green,
    NocAccent.teal => teal,
    NocAccent.blue => blue,
    NocAccent.purple => purple,
    NocAccent.pink => pink,
  };
}
