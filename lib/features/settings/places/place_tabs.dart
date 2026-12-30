// From Mornye (lib/screens/settings/places/place_tabs.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in lib/third_party/mornye. Changed for NocTune:
// its own names and imports.

import 'package:flutter/material.dart';

import '../../../third_party/mornye/material/connected_tabs.dart';
import '../../../third_party/mornye/material/settings_place.dart';

/// The parts of an open place as one connected run.
class PlaceTabs extends StatelessWidget {
  const PlaceTabs({
    super.key,
    required this.parts,
    required this.selected,
    required this.onSelected,
    this.padding = EdgeInsets.zero,
  });

  static const double height = 44;

  final List<SettingsPart> parts;
  final SettingsPart selected;
  final ValueChanged<SettingsPart> onSelected;

  /// The margin the names scroll through.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => ConnectedTabs(
    tabs: parts,
    selected: selected,
    label: (part) => part.title,
    onSelected: onSelected,
    height: height,
    padding: padding,
  );
}
