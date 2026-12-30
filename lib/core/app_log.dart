import 'dart:async';

import 'package:flutter/foundation.dart';

import '../third_party/mornye/log_redaction.dart';
import 'diagnostics.dart';

/// How much a log entry matters, by the name it goes by in the log.
enum LogLevel {
  detail('DEBUG'),
  info('INFO'),
  warning('WARN'),
  error('ERROR');

  const LogLevel(this.label);

  final String label;
}

/// One thing that happened.
typedef LogEntry = ({DateTime at, LogLevel level, String tag, String message});

String _two(int n) => '$n'.padLeft(2, '0');

/// When [entry] was, to the millisecond.
String logTime(LogEntry entry) =>
    '${_two(entry.at.hour)}:${_two(entry.at.minute)}:'
    '${_two(entry.at.second)}.${'${entry.at.millisecond}'.padLeft(3, '0')}';

/// [entries] as they are copied and shared, one to a line.
String logText(Iterable<LogEntry> entries) => [
  for (final entry in entries)
    '[${logTime(entry)}] [${entry.level.label}] [${entry.tag}] '
        '${entry.message}',
].join('\n');

/// What the app did and what went wrong since it was opened, for the Logs
/// page. It is only in memory: nothing is written down or sent anywhere.
class AppLog extends ChangeNotifier {
  AppLog._();

  static final instance = AppLog._();

  static const limit = 500;
  static const _longest = 4000;

  /// Whether [detail] is kept: what the app does step by step, for finding
  /// out how something went wrong.
  bool detailed = false;

  final _entries = <LogEntry>[];

  /// Oldest first.
  List<LogEntry> get entries => List.of(_entries);

  void error(String tag, Object message) => _add(LogLevel.error, tag, message);
  void warning(String tag, Object message) =>
      _add(LogLevel.warning, tag, message);
  void info(String tag, Object message) => _add(LogLevel.info, tag, message);

  void detail(String tag, Object message) {
    if (detailed) _add(LogLevel.detail, tag, message);
  }

  void _add(LogLevel level, String tag, Object message) {
    // Logs are shared to get help, and extensions put addresses in errors.
    var text = redactDiagnosticText('$message');
    if (text.length > _longest) text = '${text.substring(0, _longest)}…';
    if (_entries.length == limit) _entries.removeAt(0);
    _entries.add((at: DateTime.now(), level: level, tag: tag, message: text));
    notifyListeners();
  }

  void clear() {
    _entries.clear();
    notifyListeners();
  }

  /// Keeps the errors nothing in the app caught, as well as reporting them
  /// the usual way.
  void catchUnhandledErrors() {
    final print = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      if (message != null) detail('App', message);
      print(message, wrapWidth: wrapWidth);
    };
    final report = FlutterError.onError;
    FlutterError.onError = (details) {
      error('App', details.exceptionAsString());
      _keep(details.exception, details.stack);
      report?.call(details);
    };
    final dispatch = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (exception, stack) {
      error('App', exception);
      _keep(exception, stack);
      return dispatch?.call(exception, stack) ?? false;
    };
  }

  String? _kept;

  /// For the report, should the app end because of it. An error that comes
  /// with every frame is kept once.
  void _keep(Object exception, StackTrace? stack) {
    final error = redactDiagnosticText('$exception');
    if (error == _kept) return;
    _kept = error;
    final older = _entries.length > 100 ? _entries.length - 100 : 0;
    unawaited(
      recordRuntimeError(
        error,
        redactDiagnosticText('${stack ?? ''}'),
        logText(_entries.skip(older)),
      ),
    );
  }
}
