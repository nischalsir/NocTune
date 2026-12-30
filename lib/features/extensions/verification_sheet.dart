import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/tr.dart';
import '../../core/widgets/noc_dialog.dart';
import '../../core/widgets/pill_button.dart';
import 'extension_channel.dart';

/// Parsed outcome from a pasted verification link, `grant=...` snippet, or
/// bare grant token.
typedef ParsedVerificationGrant = ({String? grant, String? error});

/// Returns true when [uri] is an HTTPS web address with a host and no userinfo.
bool isSafeVerificationUrl(Uri? uri) =>
    uri != null &&
    uri.scheme == 'https' &&
    uri.host.isNotEmpty &&
    uri.userInfo.isEmpty;

/// Extracts a verification grant from a deep-link callback URL, a
/// `grant=<token>` fallback snippet, or a bare grant token. When both [text]
/// and [expectedState] carry a `state` value, they must match.
ParsedVerificationGrant parseVerificationGrant(
  String text, {
  String? expectedState,
  int depth = 0,
}) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) {
    return (
      grant: null,
      error: tr('Paste the verification link or grant code first.'),
    );
  }
  if (depth > 3) {
    return (
      grant: null,
      error: tr('Could not read a verification code from that link.'),
    );
  }

  String? grant;
  String? state;
  final uri = Uri.tryParse(trimmed);
  if (uri != null) {
    grant = _nonEmpty(
      uri.queryParameters['grant'] ?? uri.queryParameters['code'],
    );
    state = _nonEmpty(uri.queryParameters['state']);
    final nested = _nonEmpty(uri.queryParameters['cb']);
    if (grant == null && nested != null) {
      final parsedNested = parseVerificationGrant(
        nested,
        expectedState: expectedState,
        depth: depth + 1,
      );
      if (parsedNested.grant != null || parsedNested.error != null) {
        return parsedNested;
      }
    }
  }

  grant ??= _decodedMatch(
    trimmed,
    RegExp(r'(?:^|[?&#\s])(?:grant|code)=([^&#\s]+)'),
  );
  state ??= _decodedMatch(trimmed, RegExp(r'(?:^|[?&#\s])state=([^&#\s]+)'));

  if (grant != null) {
    final expected = _nonEmpty(expectedState);
    if (expected != null && state != null && state != expected) {
      return (
        grant: null,
        error:
            tr('That verification link is from an earlier attempt. '
            'Open verification again and copy the newest one.'),
      );
    }
    return (grant: grant, error: null);
  }

  if (!trimmed.contains('://') &&
      RegExp(r'^[A-Za-z0-9._~-]{8,256}$').hasMatch(trimmed)) {
    return (grant: trimmed, error: null);
  }

  return (
    grant: null,
    error:
        tr('No verification code found. Paste the link or grant=... text from '
        'the verification page.'),
  );
}

/// Walks the user through a provider's verification challenge and exchanges
/// the resulting grant for a signed session. Returns true only after the
/// exchange succeeds.
Future<bool> showExtensionVerification(
  GlobalKey<NavigatorState> navigatorKey, {
  required String extensionId,
  required String providerName,
  required String authUrl,
  String? expectedState,
  ExtensionChannel channel = const ExtensionChannel(),
}) async {
  final context = navigatorKey.currentContext;
  final uri = Uri.tryParse(authUrl.trim());
  if (context == null || !isSafeVerificationUrl(uri)) return false;

  final result = await showNocDialog<bool>(
    context,
    dismissible: true,
    builder: (_) => _VerificationDialog(
      extensionId: extensionId,
      providerName: providerName,
      uri: uri!,
      expectedState: expectedState,
      channel: channel,
    ),
  );
  return result == true;
}

class _VerificationDialog extends StatefulWidget {
  const _VerificationDialog({
    required this.extensionId,
    required this.providerName,
    required this.uri,
    required this.expectedState,
    required this.channel,
  });

  final String extensionId;
  final String providerName;
  final Uri uri;
  final String? expectedState;
  final ExtensionChannel channel;

  @override
  State<_VerificationDialog> createState() => _VerificationDialogState();
}

class _VerificationDialogState extends State<_VerificationDialog> {
  final TextEditingController _controller = TextEditingController();
  StreamSubscription<String>? _subscription;
  bool _busy = false;
  bool _closed = false;
  String? _notice;
  bool _noticeIsError = false;

  @override
  void initState() {
    super.initState();
    _subscription = widget.channel.sessionGrantCallbacks.listen((callbackUri) {
      unawaited(_exchange(callbackUri));
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _closed = true;
    _subscription?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _closeWith(bool value) {
    if (_closed || !mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    _closed = true;
    final navigator = Navigator.of(context, rootNavigator: true);
    if (route.isCurrent) {
      navigator.pop(value);
    } else {
      navigator.removeRoute(route);
    }
  }

  void _setNotice(String? text, {bool isError = false}) {
    if (_closed || !mounted) return;
    setState(() {
      _notice = text;
      _noticeIsError = isError;
    });
  }

  Future<void> _exchange(String raw) async {
    if (_busy || _closed || !mounted) return;
    final parsed = parseVerificationGrant(
      raw,
      expectedState: widget.expectedState,
    );
    final grant = parsed.grant;
    if (grant == null) {
      _setNotice(parsed.error, isError: true);
      return;
    }
    setState(() {
      _busy = true;
      _notice = tr('Verifying...');
      _noticeIsError = false;
    });
    final result = await widget.channel.completeGrantResult(
      widget.extensionId,
      grant,
    );
    if (_closed || !mounted) return;
    if (result.success) {
      _closeWith(true);
      return;
    }
    setState(() {
      _busy = false;
      _notice = result.error ?? tr('Could not complete verification. Try again.');
      _noticeIsError = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasText = _controller.text.trim().isNotEmpty;
    return NocDialogCard(
      title: tr('Verify {providerName}', {'providerName': widget.providerName}),
      actions: [
        PillButton(
          icon: CupertinoIcons.arrow_up_right_square,
          label: tr('Open verification'),
          filled: true,
          onTap: _busy
              ? null
              : () async {
                  try {
                    final launched = await launchUrl(
                      widget.uri,
                      mode: LaunchMode.externalApplication,
                    );
                    if (!launched) {
                      _setNotice(
                        tr('Could not open the browser. Copy the link '
                        'and open it manually.'),
                        isError: true,
                      );
                    }
                  } on PlatformException {
                    _setNotice(
                      tr('Could not open the browser. Copy the link '
                      'and open it manually.'),
                      isError: true,
                    );
                  }
                },
        ),
        PillButton(
          icon: hasText ? CupertinoIcons.checkmark : CupertinoIcons.doc_on_clipboard,
          label: _busy
              ? tr('Verifying...')
              : hasText
              ? tr('Confirm')
              : tr('Paste & verify'),
          onTap: _busy
              ? null
              : () async {
                  if (hasText) {
                    await _exchange(_controller.text);
                    return;
                  }
                  final data = await Clipboard.getData(Clipboard.kTextPlain);
                  final text = data?.text?.trim() ?? '';
                  if (text.isEmpty) {
                    _setNotice(tr('Clipboard is empty.'), isError: true);
                    return;
                  }
                  _controller.text = text;
                  await _exchange(text);
                },
        ),
        PillButton(
          icon: CupertinoIcons.doc_on_doc,
          label: tr('Copy link'),
          onTap: _busy
              ? null
              : () async {
                  await Clipboard.setData(
                    ClipboardData(text: widget.uri.toString()),
                  );
                  _setNotice(tr('Verification link copied.'));
                },
        ),
        PillButton(label: tr('Cancel'), onTap: _busy ? null : () => _closeWith(false)),
      ],
      children: [
        Text(
          tr('Open the verification page and complete the check. If the '
          'browser does not return automatically, wait a few seconds '
          'for the Copy button on that page, then tap Paste & verify.'),
          style: theme.textTheme.bodyMedium,
        ),
        if (_notice != null) ...[
          const SizedBox(height: 12),
          Text(
            _notice!,
            key: const ValueKey('verification-dialog-notice'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: _noticeIsError
                  ? theme.colorScheme.error
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _controller,
          enabled: !_busy,
          autocorrect: false,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            hintText: tr('Paste the verification link or code'),
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: _exchange,
        ),
      ],
    );
  }
}

String? _decodedMatch(String input, RegExp regex) {
  final raw = _nonEmpty(regex.firstMatch(input)?.group(1));
  if (raw == null) return null;
  try {
    return Uri.decodeComponent(raw);
  } on FormatException {
    return null;
  }
}

String? _nonEmpty(String? value) {
  final trimmed = value?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}
