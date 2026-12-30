// From Mornye (rust_backend/crates/extensions/src/backend/health.rs and
// lib/widgets/extension_health.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// written in Dart, asked only on the extensions' own pages, and never used to
// choose where a song comes from.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoColors, CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/tr.dart';

enum ServiceStatus {
  online('Online'),
  degraded('Degraded'),
  offline('Offline'),
  unknown('Unknown');

  const ServiceStatus(this._label);

  final String _label;
  String get label => tr(_label);

  IconData get icon => switch (this) {
    online => CupertinoIcons.check_mark_circled_solid,
    degraded => CupertinoIcons.exclamationmark_triangle,
    offline => CupertinoIcons.exclamationmark_circle,
    unknown => CupertinoIcons.question_circle,
  };

  Color color(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return switch (this) {
      online => CupertinoColors.systemGreen.resolveFrom(context),
      degraded => CupertinoColors.systemOrange.resolveFrom(context),
      offline => colors.error,
      unknown => colors.onSurfaceVariant,
    };
  }
}

/// An address that says how a service an extension depends on is doing.
@immutable
class HealthCheck {
  const HealthCheck({
    required this.label,
    required this.url,
    this.method = 'GET',
    this.serviceKey = '',
    this.required = false,
    this.timeout = const Duration(seconds: 4),
  });

  factory HealthCheck.fromMap(Map<Object?, Object?> map) {
    String text(String key, [String? other]) =>
        '${map[key] ?? (other == null ? null : map[other]) ?? ''}'.trim();
    final id = text('id');
    final label = text('label');
    final method = text('method').toUpperCase();
    final timeout = map['timeoutMs'] ?? map['timeout_ms'];
    return HealthCheck(
      label: label.isEmpty ? id : label,
      url: text('url'),
      method: method.isEmpty ? 'GET' : method,
      serviceKey: text('serviceKey', 'service_key'),
      required: map['required'] == true,
      timeout: Duration(
        milliseconds: timeout is num && timeout > 0 ? timeout.toInt() : 4000,
      ),
    );
  }

  final String label;
  final String url;
  final String method;

  /// Which of the services the address answers for.
  final String serviceKey;

  /// The extension does nothing without it.
  final bool required;
  final Duration timeout;

  /// Why this address isn't asked, or null when it may be. Only the hosts the
  /// extension declares are, and never one on the listener's own network.
  String? refusal(List<String> permissions) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return tr('Its address is invalid');
    if (!uri.isScheme('https')) return tr('Its address is not secure');
    final host = uri.host.toLowerCase();
    final address = InternetAddress.tryParse(host);
    if (host == 'localhost' ||
        host.endsWith('.local') ||
        address != null && _isPrivate(address)) {
      return tr('Its address is on a local network');
    }
    if (method != 'GET' && method != 'HEAD') {
      return tr('It asks for more than a look');
    }
    final allowed = permissions.any((permission) {
      if (!permission.startsWith('network:')) return false;
      final domain = permission.substring(8).toLowerCase();
      return domain == '*' ||
          domain == host ||
          domain.startsWith('*.') && host.endsWith(domain.substring(1));
    });
    return allowed ? null : tr('The extension does not declare its address');
  }
}

bool _isPrivate(InternetAddress address) {
  final bytes = address.rawAddress;
  if (address.isLoopback || address.isLinkLocal || address.isMulticast) {
    return true;
  }
  if (address.type == InternetAddressType.IPv4) {
    return bytes[0] == 10 ||
        bytes[0] == 0 ||
        bytes[0] == 172 && bytes[1] >= 16 && bytes[1] < 32 ||
        bytes[0] == 192 && bytes[1] == 168;
  }
  return bytes[0] & 0xfe == 0xfc || bytes.take(10).every((byte) => byte == 0);
}

/// How one service answered.
@immutable
class HealthResult {
  const HealthResult(
    this.check,
    this.status, {
    this.code,
    this.latency = Duration.zero,
    this.message = '',
  });

  final HealthCheck check;
  final ServiceStatus status;
  final int? code;
  final Duration latency;
  final String message;
}

/// How all the services of an extension answered, as one.
@immutable
class ServiceHealth {
  const ServiceHealth(this.results, this.checkedAt);

  final List<HealthResult> results;
  final DateTime checkedAt;

  ServiceStatus get status {
    var status = ServiceStatus.online;
    for (final result in results) {
      status = switch ((result.status, result.check.required, status)) {
        (ServiceStatus.offline, true, _) => ServiceStatus.offline,
        (ServiceStatus.offline, false, ServiceStatus.online) ||
        (
          ServiceStatus.degraded,
          _,
          ServiceStatus.online,
        ) => ServiceStatus.degraded,
        (ServiceStatus.unknown, _, ServiceStatus.online) =>
          ServiceStatus.unknown,
        _ => status,
      };
    }
    return status;
  }

  /// How long this is worth showing without asking again.
  Duration get keeps => status == ServiceStatus.unknown
      ? const Duration(minutes: 2)
      : const Duration(minutes: 10);
}

/// What an address answered.
typedef HealthAnswer = ({int code, List<int> body});
typedef HealthFetch = Future<HealthAnswer> Function(HealthCheck check);

const _mostBytes = 64 * 1024;

/// Asks over HTTPS and reads the start of the answer.
Future<HealthAnswer> fetchHealth(HealthCheck check) async {
  final client = HttpClient()..connectionTimeout = check.timeout;
  try {
    return await () async {
      final request = await client.openUrl(check.method, Uri.parse(check.url));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close();
      final body = <int>[];
      await for (final chunk in response) {
        body.addAll(chunk);
        if (body.length >= _mostBytes) break;
      }
      return (code: response.statusCode, body: body);
    }().timeout(check.timeout);
  } finally {
    client.close(force: true);
  }
}

Future<HealthResult> runHealthCheck(
  HealthCheck check,
  List<String> permissions,
  HealthFetch fetch,
) async {
  if (check.refusal(permissions) case final refusal?) {
    return HealthResult(check, ServiceStatus.offline, message: refusal);
  }
  final watch = Stopwatch()..start();
  try {
    final (:code, :body) = await fetch(check);
    final latency = watch.elapsed;
    if (code < 200 || code >= 300) {
      return HealthResult(
        check,
        ServiceStatus.offline,
        code: code,
        latency: latency,
      );
    }
    final (status, message) = check.method == 'HEAD'
        ? (ServiceStatus.online, '')
        : classifyHealth(body, check.serviceKey);
    return HealthResult(
      check,
      status,
      code: code,
      latency: latency,
      message: message,
    );
  } on Exception {
    // Not reached says as much about this connection as about the service.
    return HealthResult(
      check,
      ServiceStatus.unknown,
      message: tr("It couldn't be reached"),
    );
  }
}

/// Reads what a service says of itself, or of [key] among its services. An
/// answer that isn't a report counts as online: it did answer.
(ServiceStatus, String) classifyHealth(List<int> body, String key) {
  final Object? payload;
  try {
    payload = jsonDecode(utf8.decode(body, allowMalformed: true));
  } on FormatException {
    return (ServiceStatus.online, '');
  }
  if (payload is! Map) return (ServiceStatus.online, '');
  final services = payload['services'];
  if (key.isNotEmpty && services is Map) {
    final service = services[key];
    if (service is! Map) {
      return (
        ServiceStatus.unknown,
        tr('It says nothing about "{key}"', {'key': key}),
      );
    }
    String text(String field) => switch (service[field]) {
      final String value => value.trim(),
      _ => '',
    };
    final message = text('error');
    final transient = [
      'detail',
      'error',
      'label',
    ].any((f) => _passing(text(f)));
    final ok = service['ok'];
    final status = switch (service['status']) {
      final num code => switch (code.toInt()) {
        >= 200 && < 300 => ServiceStatus.online,
        500 when ok == true => ServiceStatus.online,
        401 || 403 => ServiceStatus.degraded,
        408 || 429 || 502 || 503 || 504 => ServiceStatus.unknown,
        _ => transient ? ServiceStatus.unknown : ServiceStatus.offline,
      },
      _
          when const {
            'auth_required',
            'authorization_required',
            'login_required',
            'unauthorized',
          }.contains(text('detail').toLowerCase()) =>
        ServiceStatus.degraded,
      _ when transient => ServiceStatus.unknown,
      _ when ok is bool => ok ? ServiceStatus.online : ServiceStatus.offline,
      final Object? word => _word('$word') ?? ServiceStatus.unknown,
    };
    return (status, message);
  }
  final said = switch (payload['status']) {
    final String value => value.trim(),
    _ => '',
  };
  final status = _word(said) ?? ServiceStatus.online;
  return (
    status == ServiceStatus.offline &&
            _passing(utf8.decode(body, allowMalformed: true))
        ? ServiceStatus.unknown
        : status,
    '',
  );
}

ServiceStatus? _word(String word) => switch (word.trim().toLowerCase()) {
  'ok' ||
  'up' ||
  'online' ||
  'healthy' ||
  'operational' => ServiceStatus.online,
  'degraded' || 'partial' || 'warning' || 'warn' => ServiceStatus.degraded,
  'down' ||
  'offline' ||
  'error' ||
  'failed' ||
  'fail' ||
  'unhealthy' => ServiceStatus.offline,
  _ => null,
};

bool _passing(String message) {
  final text = message.toLowerCase();
  return [
    tr('deadline exceeded'),
    'timeout',
    tr('timed out'),
    tr('temporarily unavailable'),
    tr('try again'),
  ].any(text.contains);
}
