import 'package:flutter_test/flutter_test.dart';
import 'package:noctune/core/app_log.dart';
import 'package:noctune/core/diagnostics.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final log = AppLog.instance;
  tearDown(log.clear);

  test('keys and tokens stay out of the log', () {
    log
      ..error('Net', 'GET https://a.example/x?token=abc123&id=7')
      ..error('Net', 'Authorization: Bearer abc123');
    expect(logText(log.entries), isNot(contains('abc123')));
    expect(log.entries.first.message, contains('id=7'));
  });

  test('an uncaught error is kept with only a few entries in the log', () {
    log.catchUnhandledErrors();
    final before = log.entries.length;
    TestWidgetsFlutterBinding.instance.platformDispatcher.onError!(
      StateError('gone'),
      StackTrace.current,
    );
    expect(log.entries, hasLength(before + 1));
  });

  test('a report of a crash reads as text', () {
    final report = AppCrashReport.fromMap({
      'timestamp': 0,
      'reason': 'App stopped responding',
      'reason_code': 6,
      'trace': 'main at x?token=abc123',
    });
    expect(report.isAnr, isTrue);
    expect(report.report, contains('Exit reason: App stopped responding'));
    expect(report.report, isNot(contains('abc123')));
  });
}
