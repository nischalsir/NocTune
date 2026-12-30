// The report is from Mornye (lib/models/app_crash_report.dart and
// lib/utils/logger.dart), https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: read from
// NocTune's own channel, and only what Android tells.

import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../third_party/mornye/log_redaction.dart';
import 'app_log.dart';

const _channel = MethodChannel('noctune/diagnostics');

/// How the app ended unexpectedly the last time it did.
class AppCrashReport {
  AppCrashReport.fromMap(Map<String, Object?> values)
    : reason = redactDiagnosticText(values['reason'] as String? ?? ''),
      description = redactDiagnosticText(
        values['description'] as String? ?? '',
      ),
      // ApplicationExitInfo.REASON_ANR.
      isAnr = values['reason_code'] == 6,
      report = _formatReport(values);

  final String reason;
  final String description;
  final bool isAnr;
  final String report;

  static String _formatReport(Map<String, Object?> values) {
    final report = StringBuffer('NocTune crash report\n');
    final time = DateTime.fromMillisecondsSinceEpoch(
      (values['timestamp']! as num).toInt(),
    );
    report.writeln('Crash time: ${time.toUtc().toIso8601String()}');
    for (final (key, label) in const [
      ('version', 'App version'),
      ('device', 'Device'),
      ('android', 'Android'),
      ('sdk', 'Android SDK'),
      ('abis', 'ABIs'),
      ('reason', 'Exit reason'),
      ('reason_code', 'Android exit reason code'),
      ('description', 'Original error'),
      ('status', 'Exit status / signal'),
      ('process_name', 'Process name'),
      ('process_id', 'Process ID'),
      ('importance_code', 'Process importance before exit (Android code)'),
      ('importance_label', 'Process state before exit'),
      ('session_duration_ms', 'Session duration before exit (ms)'),
      ('pss_kb', 'Last sampled PSS (KB)'),
      ('rss_kb', 'Last sampled RSS (KB)'),
    ]) {
      final value = values[key]?.toString() ?? '';
      if (value.isNotEmpty) report.writeln('$label: $value');
    }
    final trace = values['trace'] as String? ?? '';
    report.writeln(
      '\nCrash stack trace:\n${trace.isEmpty ? 'Android did not provide a '
                'stack trace for this process exit.' : trace}',
    );
    for (final (key, label) in const [
      ('trace_error', 'Trace availability'),
      (
        'runtime_error',
        'Last unhandled Dart/Flutter error before exit (context)',
      ),
      ('runtime_stack', 'Dart/Flutter stack trace'),
      ('recent_logs', 'Recent app logs before that error'),
    ]) {
      final value = values[key] as String? ?? '';
      if (value.isNotEmpty) report.writeln('\n$label:\n$value');
    }
    return redactDiagnosticText(report.toString());
  }
}

final latestAppCrashProvider = FutureProvider.autoDispose<AppCrashReport?>((
  ref,
) async {
  try {
    final report = await _channel.invokeMapMethod<String, Object?>('lastCrash');
    return report == null ? null : AppCrashReport.fromMap(report);
  } on Exception {
    return null; // Only Android keeps one.
  }
});

/// Saves context for a later confirmed process crash.
Future<void> recordRuntimeError(String error, String stack, String logs) async {
  try {
    await _channel.invokeMethod<void>('runtimeError', {
      'error': error,
      'stack': stack,
      'logs': logs,
    });
  } on Object {
    // An error while an error is kept must not make another.
  }
}

/// The whole log with what a bug report needs to know beside it.
Future<String> exportLog({required bool performanceMode}) async {
  final entries = AppLog.instance.entries;
  final info = await PackageInfo.fromPlatform();
  Map<String, Object?> device = const {};
  try {
    device =
        await _channel.invokeMapMethod<String, Object?>('device') ?? device;
  } on Exception {
    // Another system than Android.
  }
  int count(LogLevel level) =>
      entries.where((entry) => entry.level == level).length;
  final line = '=' * 60;
  return [
    line,
    'NOCTUNE LOG EXPORT',
    line,
    '',
    '--- App Information ---',
    'App Version: ${info.version} (Build ${info.buildNumber})',
    'Generated: ${DateTime.now().toIso8601String()}',
    '',
    if (device.isNotEmpty) ...[
      '--- Device Information ---',
      'Device: ${device['device']}',
      'Android Version: ${device['android']} (SDK ${device['sdk']})',
      'Supported ABIs: ${device['abis']}',
      '',
    ],
    '--- Rendering ---',
    ui.ImageFilter.isShaderFilterSupported
        ? 'Renderer: Impeller (shader filters supported)'
        : 'Renderer: Skia (no shader filters)',
    'Performance Mode: ${performanceMode ? 'on' : 'off'}',
    '',
    '--- Log Summary ---',
    'Total Entries: ${entries.length}',
    'Errors: ${count(LogLevel.error)}',
    'Warnings: ${count(LogLevel.warning)}',
    'Info: ${count(LogLevel.info)}',
    'Debug: ${count(LogLevel.detail)}',
    '',
    line,
    'LOG ENTRIES',
    line,
    '',
    logText(entries),
  ].join('\n');
}
