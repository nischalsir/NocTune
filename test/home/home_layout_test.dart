import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/third_party/mornye/home_layout.dart';

void main() {
  test('Home ships with every section, in order', () {
    const layout = HomeLayout();

    expect(layout.parts, HomePart.values);
    expect(HomePart.values.every(layout.shows), isTrue);
    expect(layout.isDefault, isTrue);
  });

  test('an order and what is hidden survive being saved', () {
    final layout = const HomeLayout()
        .withOrder([
          HomePart.recommended,
          HomePart.quickPlay,
          HomePart.topPicks,
          HomePart.recentlyPlayed,
          HomePart.recentlyAdded,
        ])
        .withVisible(HomePart.topPicks, false);

    final read = HomeLayout.fromJson(jsonDecode(jsonEncode(layout)));

    expect(read, layout);
    expect(read.parts.first, HomePart.recommended);
    expect(read.shows(HomePart.topPicks), isFalse);
    expect(read.withVisible(HomePart.topPicks, true).hidden, isEmpty);
  });

  test('a section the saved order does not know follows the one before it', () {
    const layout = HomeLayout(
      order: ['recentlyAdded', 'topPicks', 'gone', 'topPicks'],
    );

    expect(layout.parts, [
      HomePart.recentlyAdded,
      HomePart.recommended,
      HomePart.topPicks,
      HomePart.shortcuts,
      HomePart.recentlyPlayed,
      HomePart.quickPlay,
      HomePart.pins,
    ]);
  });

  test('a damaged layout still gives a Home', () {
    for (final json in [
      null,
      3,
      'text',
      <Object>[],
      {'order': 5, 'hidden': 'x'},
      {
        'order': [1, null],
        'hidden': [<Object>[]],
      },
    ]) {
      expect(HomeLayout.fromJson(json), const HomeLayout(), reason: '$json');
    }
  });
}
