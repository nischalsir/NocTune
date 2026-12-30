// From Mornye (lib/controllers/home_search_logic.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// the options carry their names and icons, and any kind of result is sorted
// by the same function.

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../core/tr.dart';

enum SearchSort {
  defaultOrder('Default', CupertinoIcons.sort_down),
  titleAsc('Title (A–Z)', CupertinoIcons.textformat),
  titleDesc('Title (Z–A)', CupertinoIcons.textformat),
  artistAsc('Artist (A–Z)', CupertinoIcons.music_mic),
  artistDesc('Artist (Z–A)', CupertinoIcons.music_mic),
  durationAsc('Shortest first', CupertinoIcons.timer),
  durationDesc('Longest first', CupertinoIcons.timer),
  dateAsc('Oldest first', CupertinoIcons.calendar),
  dateDesc('Newest first', CupertinoIcons.calendar);

  const SearchSort(this._label, this.icon);

  final String _label;
  String get label => tr(_label);
  final IconData icon;

  /// [items] in this order. Those without a date come last either way.
  List<T> apply<T>(
    List<T> items, {
    required String Function(T item) title,
    required String Function(T item) artist,
    required Duration Function(T item) duration,
    required String Function(T item) date,
  }) {
    List<T> by<K extends Comparable<K>>(
      K Function(T item) read, {
      bool descending = false,
      bool Function(K key)? last,
    }) {
      // Each key is read once, outside the comparisons.
      final keyed = [for (final item in items) (read(item), item)];
      keyed.sort((a, b) {
        if (last != null && last(a.$1) != last(b.$1)) {
          return last(a.$1) ? 1 : -1;
        }
        return descending ? b.$1.compareTo(a.$1) : a.$1.compareTo(b.$1);
      });
      return [for (final entry in keyed) entry.$2];
    }

    return switch (this) {
      defaultOrder => items,
      titleAsc || titleDesc => by<String>(
        (item) => title(item).toLowerCase(),
        descending: this == titleDesc,
      ),
      artistAsc || artistDesc => by<String>(
        (item) => artist(item).toLowerCase(),
        descending: this == artistDesc,
      ),
      durationAsc || durationDesc => by<num>(
        (item) => duration(item).inMilliseconds,
        descending: this == durationDesc,
      ),
      dateAsc || dateDesc => by<String>(
        date,
        descending: this == dateDesc,
        last: (date) => date.isEmpty,
      ),
    };
  }
}
