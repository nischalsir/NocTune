import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../third_party/mornye/service_health.dart';
import 'extension_models.dart';

/// How a service is asked. Replaced in tests.
final healthFetchProvider = Provider<HealthFetch>((ref) => fetchHealth);

/// How the services behind each extension are doing, by extension. Known only
/// for those [check] was called for, and never used to choose a source.
class ExtensionHealth extends Notifier<Map<String, ServiceHealth>> {
  final _asking = <String>{};

  @override
  Map<String, ServiceHealth> build() => const {};

  /// Asks the services of [extension], unless the last answer still holds and
  /// [again] is false.
  Future<void> check(InstalledExtension extension, {bool again = false}) async {
    final id = extension.id;
    final checks = extension.healthChecks;
    if (checks.isEmpty) return;
    final last = state[id];
    if (!again &&
        last != null &&
        DateTime.now().difference(last.checkedAt) < last.keeps) {
      return;
    }
    if (!_asking.add(id)) return;
    final fetch = ref.read(healthFetchProvider);
    try {
      final results = await Future.wait([
        for (final check in checks)
          runHealthCheck(check, extension.permissions, fetch),
      ]);
      if (!ref.mounted) return;
      state = {...state, id: ServiceHealth(results, DateTime.now())};
    } finally {
      _asking.remove(id);
    }
  }
}

final extensionHealthProvider =
    NotifierProvider<ExtensionHealth, Map<String, ServiceHealth>>(
      ExtensionHealth.new,
    );
