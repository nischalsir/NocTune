import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';

/// The searches the user has made lately, newest first, kept on the device.
class SearchHistory extends Notifier<List<String>> {
  static const _key = 'search_history';
  static const _coversKey = 'search_history_covers';

  /// How many searches are remembered.
  static const limit = 10;

  @override
  List<String> build() =>
      ref.watch(sharedPreferencesProvider).getStringList(_key) ?? const [];

  /// The picture of what was last used from each search, for the searches
  /// that have one.
  Map<String, String> get covers {
    try {
      final kept = jsonDecode(
        ref.read(sharedPreferencesProvider).getString(_coversKey) ?? '{}',
      );
      return {
        if (kept is Map)
          for (final MapEntry(:key, :value) in kept.entries)
            if (key is String && value is String) key: value,
      };
    } on FormatException {
      return const {};
    }
  }

  /// Puts [query] at the top. One made before moves up rather than being
  /// listed twice, whatever its capitals. [cover] is of what was used from it.
  void add(String query, {String? cover}) {
    final search = query.trim();
    if (search.isEmpty) return;
    if (cover != null && cover.isNotEmpty) {
      final covers = {...this.covers, search: cover}
        ..removeWhere((kept, _) => kept != search && !state.contains(kept));
      ref
          .read(sharedPreferencesProvider)
          .setString(_coversKey, jsonEncode(covers));
    }
    _save(
      [
        search,
        for (final earlier in state)
          if (earlier.toLowerCase() != search.toLowerCase()) earlier,
      ].take(limit).toList(),
    );
  }

  void remove(String search) => _save([
    for (final earlier in state)
      if (earlier != search) earlier,
  ]);

  void clear() {
    ref.read(sharedPreferencesProvider).remove(_coversKey);
    _save(const []);
  }

  void _save(List<String> searches) {
    ref.read(sharedPreferencesProvider).setStringList(_key, searches);
    state = searches;
  }
}

final searchHistoryProvider = NotifierProvider<SearchHistory, List<String>>(
  SearchHistory.new,
);
