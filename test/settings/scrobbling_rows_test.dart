import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/features/settings/pages/scrobbling_rows.dart';

import 'harness.dart';

void main() {
  late SettingsHarness app;
  setUp(() => app = SettingsHarness());

  Future<void> open(WidgetTester tester) => app.pump(
    tester,
    const Scaffold(body: SingleChildScrollView(child: ScrobblingRows())),
  );

  Finder field(String label) => find.widgetWithText(TextField, label);

  testWidgets('ListenBrainz connects with its token, and lets go again', (
    tester,
  ) async {
    await open(tester);
    // No Last.fm key in this build, so it isn't offered.
    expect(find.text('Connect Last.fm'), findsNothing);
    expect(find.text('Connect Libre.fm'), findsOneWidget);
    expect(find.text('Scrobbling'), findsNothing);

    await tapText(tester, 'Connect ListenBrainz');
    await tester.enterText(field('User token'), 'my-token');
    await tester.enterText(
      field('Server address (optional)'),
      'http://music.example.test',
    );
    await tester.pump();
    final connect = find.text('Connect ListenBrainz').last;
    await tester.tap(connect);
    await tester.pumpAndSettle();
    // A token never leaves over plain http.
    expect(find.textContaining('Use an https:// address'), findsOneWidget);
    expect(app.listenBrainz.urls, isEmpty);

    await tester.enterText(field('Server address (optional)'), '');
    await tester.pump();
    await tester.tap(connect);
    await tester.pumpAndSettle();
    expect(find.text('listener'), findsOneWidget);
    expect(app.listenBrainz.urls.single.host, 'api.listenbrainz.org');
    final service = app.scrobbling.listenBrainz;
    expect(service.enabled, isTrue);

    await tester.tap(switchOf('Scrobbling'));
    await tester.pumpAndSettle();
    expect(service.enabled, isFalse);
    expect(find.textContaining('Turn on Scrobbling first.'), findsOneWidget);

    await tapText(tester, 'Disconnect ListenBrainz');
    expect(service.connected, isFalse);
    expect(find.text('Scrobbling'), findsNothing);
  });

  testWidgets('a token that is refused says so', (tester) async {
    app.listenBrainz.tokenValid = false;
    await open(tester);
    await tapText(tester, 'Connect ListenBrainz');
    await tester.enterText(field('User token'), 'wrong');
    await tester.pump();
    await tester.tap(find.text('Connect ListenBrainz').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('This token was not accepted'), findsOneWidget);
    expect(app.scrobbling.listenBrainz.connected, isFalse);
  });
}
