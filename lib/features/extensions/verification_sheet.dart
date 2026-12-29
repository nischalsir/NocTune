import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import 'extension_channel.dart';

String? _grantFromCallback(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  String? grant;
  final uri = Uri.tryParse(trimmed);
  if (uri != null) {
    grant = uri.queryParameters['grant'] ?? uri.queryParameters['code'];
    final nested = uri.queryParameters['cb'];
    if ((grant == null || grant.isEmpty) && nested != null) {
      grant = _grantFromCallback(nested);
    }
  }
  grant ??= RegExp(r'(?:^|[?&#\s])(?:grant|code)=([^&#\s]+)')
      .firstMatch(trimmed)
      ?.group(1);
  if (grant == null || grant.isEmpty) return null;
  return Uri.decodeComponent(grant);
}

/// Walks the user through a provider's verification challenge and exchanges
/// the resulting grant for a signed session. Returns true on success.
Future<bool> showExtensionVerification(
  GlobalKey<NavigatorState> navigatorKey, {
  required String extensionId,
  required String providerName,
  required String authUrl,
  ExtensionChannel channel = const ExtensionChannel(),
}) async {
  final completer = Completer<String?>();
  StreamSubscription<String>? subscription;
  subscription = channel.sessionGrantCallbacks.listen(
    (uri) {
      final grant = _grantFromCallback(uri);
      if (grant != null && !completer.isCompleted) completer.complete(grant);
    },
    onError: (_) {
      if (!completer.isCompleted) completer.complete(null);
    },
  );

  final controller = TextEditingController();
  Future<void> submit(String? raw) async {
    final grant = _grantFromCallback(raw ?? '') ?? (raw ?? '').trim();
    if (grant.isEmpty || completer.isCompleted) return;
    completer.complete(grant);
  }

  try {
    final context = navigatorKey.currentContext;
    if (context == null) return false;
    final granted = await showNocDialog<bool>(
      context,
      dismissible: true,
      builder: (dialogContext) => NocDialogCard(
        title: 'Verify $providerName',
        actions: [
          PillButton(
            label: 'Open verification',
            filled: true,
            onTap: () async {
              final uri = Uri.tryParse(authUrl);
              if (uri != null) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
          ),
          PillButton(
            label: 'Confirm',
            onTap: () => submit(controller.text),
          ),
          PillButton(
            label: 'Cancel',
            onTap: () => Navigator.of(dialogContext).pop(false),
          ),
        ],
        children: [
          Text(
            'Open the verification page, complete the challenge, then return '
            'here. NocTune also detects the verification link automatically.',
            style: Theme.of(dialogContext).textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            autocorrect: false,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              hintText: 'Paste the verification link or code',
            ),
            onSubmitted: submit,
          ),
        ],
      ),
    );
    final grant = completer.isCompleted ? await completer.future : null;
    if (granted != true || grant == null || grant.isEmpty) return false;
    return await channel.completeGrant(extensionId, grant);
  } finally {
    controller.dispose();
    await subscription.cancel();
  }
}
