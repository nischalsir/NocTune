import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app/providers.dart';

/// One choice in the settings: the name it is kept under and what it is until
/// it is changed.
class KeptOption<T extends Object> {
  const KeptOption(this.key, this.initial);

  final String key;
  final T initial;
}

/// What was chosen for every [KeptOption].
@immutable
class KeptOptions {
  const KeptOptions(this._prefs, [this._changed = const {}]);

  final SharedPreferences _prefs;

  /// What changed since the app was opened.
  final Map<String, Object> _changed;

  T of<T extends Object>(KeptOption<T> option) =>
      switch (_changed[option.key] ?? _prefs.get(option.key)) {
        final T value => value,
        _ => option.initial,
      };

  /// The one of [values] that [option] names, or the first.
  T named<T extends Enum>(KeptOption<String> option, List<T> values) =>
      values.asNameMap()[of(option)] ?? values.first;
}

class KeptOptionsController extends Notifier<KeptOptions> {
  @override
  KeptOptions build() => KeptOptions(ref.watch(sharedPreferencesProvider));

  /// Changes one choice, and keeps it for the next launch.
  void set<T extends Object>(KeptOption<T> option, T value) {
    state = KeptOptions(state._prefs, {...state._changed, option.key: value});
    keepOption(state._prefs, option.key, value);
  }
}

/// Writes [value] under [key] as the kind of value it is.
void keepOption(SharedPreferences prefs, String key, Object value) =>
    switch (value) {
      final bool value => prefs.setBool(key, value),
      final int value => prefs.setInt(key, value),
      final double value => prefs.setDouble(key, value),
      final String value => prefs.setString(key, value),
      _ => throw ArgumentError.value(value, key),
    };

final keptOptionsProvider =
    NotifierProvider<KeptOptionsController, KeptOptions>(
      KeptOptionsController.new,
    );
