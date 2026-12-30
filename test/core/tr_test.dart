import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/core/tr.dart';

void main() {
  test('names and numbers go into the words', () {
    expect(tr('Profile'), 'Profile');
    expect(tr('Mostly {genre}', {'genre': 'Pop'}), 'Mostly Pop');
    const days = '{count, plural, =1{1 day} other{{count} days}}';
    expect(tr(days, {'count': 1}), '1 day');
    expect(tr(days, {'count': 0}), '0 days');
    expect(tr(days, {'count': 12}), '12 days');
    expect(
      tr('{plays, plural, =1{1 play} other{{plays} plays}} on {day}', {
        'plays': 3,
        'day': 'Monday',
      }),
      '3 plays on Monday',
    );
  });
}
