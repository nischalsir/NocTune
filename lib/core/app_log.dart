import 'package:flutter/foundation.dart';

/// How much a log entry matters.
enum LogLevel {
  error('Errors'),
  warning('Warnings'),
  info('Info');

  const LogLevel(this.label);

  /// What a list of them is called.
  final String label;
}

/// One thing that happened.
typedef LogEntry = ({DateTime at, LogLevel level, String tag, String message});

/// What the app did and what went wrong since it was opened, for the Logs
/// page. It is only in memory: nothing is written down or sent anywhere.
class AppLog extends ChangeNotifier {
  AppLog._();

  static final instance = AppLog._();

  static const limit = 500;

  final _entries = <LogEntry>[];

  /// Newest first.
  List<LogEntry> get entries => _entries.reversed.toList();

  void error(String tag, Object message) => _add(LogLevel.error, tag, message);
  void warning(String tag, Object message) =>
      _add(LogLevel.warning, tag, message);
  void info(String tag, Object message) => _add(LogLevel.info, tag, message);

  void _add(LogLevel level, String tag, Object message) {
    if (_entries.length == limit) _entries.removeAt(0);
    _entries.add((
      at: DateTime.now(),
      level: level,
      tag: tag,
      message: '$message',
    ));
    notifyListeners();
  }

  void clear() {
    _entries.clear();
    notifyListeners();
  }

  /// Keeps the errors nothing in the app caught, as well as reporting them
  /// the usual way.
  void catchUnhandledErrors() {
    final report = FlutterError.onError;
    FlutterError.onError = (details) {
      error('App', details.exceptionAsString());
      report?.call(details);
    };
    final dispatch = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (exception, stack) {
      error('App', exception);
      return dispatch?.call(exception, stack) ?? false;
    };
  }
}
