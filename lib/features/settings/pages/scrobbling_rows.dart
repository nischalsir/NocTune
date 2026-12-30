// From Mornye (lib/widgets/scrobble_settings.dart and lastfm_settings.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// only the phone's glass style, with ListenBrainz's token asked for in
// NocTune's dialog.

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tr.dart';
import '../../../core/widgets/noc_dialog.dart';
import '../../../core/widgets/pill_button.dart';
import '../../../third_party/mornye/material/look_icon.dart';
import '../../../third_party/mornye/scrobbling/lastfm_service.dart';
import '../../../third_party/mornye/scrobbling/listenbrainz_api.dart';
import '../../../third_party/mornye/scrobbling/listenbrainz_service.dart';
import '../../../third_party/mornye/scrobbling/scrobbler.dart';
import '../../../third_party/mornye/settings_rows.dart';
import '../../playback/scrobbling.dart';
import '../settings_actions.dart';

/// The accounts that keep a record of what is listened to.
class ScrobblingRows extends ConsumerStatefulWidget {
  const ScrobblingRows({super.key});

  @override
  ConsumerState<ScrobblingRows> createState() => _ScrobblingRowsState();
}

class _ScrobblingRowsState extends ConsumerState<ScrobblingRows> {
  /// The address typed last, for another try.
  String _server = '';

  @override
  void initState() {
    super.initState();
    for (final service in ref.read(scrobblingProvider).services) {
      unawaited(service.initialize());
    }
  }

  Future<void> _connectListenBrainz(ListenBrainzService service) async {
    final entry = await showNocDialog<(String, String)>(
      context,
      builder: (_) => _ListenBrainzDialog(server: _server),
    );
    if (entry == null || !mounted) return;
    final (token, server) = entry;
    _server = server;
    await service.connect(token, server: server);
  }

  List<Widget> _lastfm(LastfmService service, String name) => [
    SettingsItem(
      title: service.connected
          ? service.username!
          : service.busy
          ? tr('Connecting to {name}...', {'name': name})
          : service.awaitingAuthorization
          ? tr('Finish connecting')
          : tr('Connect {name}', {'name': name}),
      subtitle: service.awaitingAuthorization
          ? tr(
              'Approve access in your browser, then come back to NocTune. If it '
              'does not connect on its own, choose Finish connecting.',
            )
          : _about(name),
      showChevron: !service.connected,
      onTap: service.busy || service.connected
          ? null
          : () => unawaited(
              service.awaitingAuthorization
                  ? service.finishConnection()
                  : service.beginConnection(),
            ),
    ),
    SettingsReveal(
      visible: service.awaitingAuthorization,
      child: SettingsItem(
        title: tr('Cancel'),
        showChevron: false,
        onTap: service.cancelConnection,
      ),
    ),
    ..._account(service, name),
  ];

  List<Widget> _listenBrainz(ListenBrainzService service) {
    final name = tr('ListenBrainz');
    final server = service.server;
    return [
      SettingsItem(
        title: service.connected
            ? service.username!
            : service.busy
            ? tr('Connecting to {name}...', {'name': name})
            : tr('Connect {name}', {'name': name}),
        subtitle: server != null && server != listenBrainzDefaultServer
            ? tr('Server: {server}', {'server': server})
            : _about(name),
        showChevron: !service.connected,
        onTap: service.busy || service.connected
            ? null
            : () => unawaited(_connectListenBrainz(service)),
      ),
      ..._account(service, name),
    ];
  }

  String _about(String name) => tr(
    'Track your listening and show what is playing on {name}.',
    {'name': name},
  );

  /// The rows below a service's own: its switches, waiting listens, the
  /// latest problem and the way out.
  List<Widget> _account(Scrobbler service, String name) {
    final needsScrobbling = tr('Turn on Scrobbling first.');
    final pending = service.pendingCount;
    return [
      SettingsReveal(
        visible: service.connected,
        child: SettingsSwitchItem(
          title: tr('Scrobbling'),
          subtitle: tr('Send songs you listen to in NocTune to {name}.', {
            'name': name,
          }),
          value: service.enabled,
          onChanged: (enabled) => unawaited(service.setEnabled(enabled)),
        ),
      ),
      SettingsReveal(
        visible: service.connected,
        child: SettingsDimmed(
          enabled: service.enabled,
          child: SettingsSwitchItem(
            title: tr('Show Now Playing'),
            subtitle: [
              tr('Show the current song on your {name} profile.', {
                'name': name,
              }),
              if (!service.enabled) needsScrobbling,
            ].join('\n\n'),
            value: service.nowPlaying,
            onChanged: (enabled) => unawaited(service.setNowPlaying(enabled)),
          ),
        ),
      ),
      SettingsReveal(
        visible: pending > 0,
        child: SettingsItem(
          title: pending == 1
              ? tr('1 scrobble waiting to sync')
              : tr('{pending} scrobbles waiting to sync', {'pending': pending}),
          subtitle: service.connected && !service.enabled
              ? needsScrobbling
              : null,
          showChevron: false,
          onTap: service.enabled ? () => unawaited(service.flush()) : null,
        ),
      ),
      if (service.problem case final problem?)
        SettingsItem(
          title: _problem(problem, name),
          showChevron: false,
          onTap: problem == ScrobbleProblem.storage
              ? () => unawaited(service.retry())
              : null,
        ),
      SettingsReveal(
        visible: service.connected,
        child: SettingsItem(
          title: tr('Disconnect {name}', {'name': name}),
          showChevron: false,
          onTap: () => unawaited(service.disconnect()),
        ),
      ),
    ];
  }

  String _problem(ScrobbleProblem problem, String name) => switch (problem) {
    ScrobbleProblem.connection => tr(
      '{name} could not be reached. Saved scrobbles will be retried '
      'automatically.',
      {'name': name},
    ),
    ScrobbleProblem.storage => tr(
      "{name} settings could not be saved. Check access to this device's "
      'secure storage and try again.',
      {'name': name},
    ),
    ScrobbleProblem.pending => tr(
      'Access has not been approved yet. Finish authorizing NocTune in your '
      'browser.',
    ),
    ScrobbleProblem.expired => tr(
      'This connection request expired. Connect again to continue.',
    ),
    ScrobbleProblem.reauthenticate => tr(
      'Your {name} connection expired. Connect again to resume scrobbling.',
      {'name': name},
    ),
    ScrobbleProblem.unavailable => tr(
      '{name} is not accepting scrobbles from NocTune right now.',
      {'name': name},
    ),
    ScrobbleProblem.rejected => tr(
      "{name} rejected a scrobble. Check the song's title and artist tags.",
      {'name': name},
    ),
    ScrobbleProblem.invalidToken => tr(
      'This token was not accepted. Check it and try again.',
    ),
    ScrobbleProblem.insecureServer => _insecureServer,
  };

  @override
  Widget build(BuildContext context) {
    final scrobbling = ref.watch(scrobblingProvider);
    return ListenableBuilder(
      listenable: scrobbling.changes,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (scrobbling.lastfm.configured) ...[
            SettingsSectionHeader(tr('Last.fm')),
            SettingsGroup(children: _lastfm(scrobbling.lastfm, tr('Last.fm'))),
          ],
          SettingsSectionHeader(tr('Libre.fm')),
          SettingsGroup(children: _lastfm(scrobbling.librefm, tr('Libre.fm'))),
          SettingsSectionHeader(tr('ListenBrainz')),
          SettingsGroup(children: _listenBrainz(scrobbling.listenBrainz)),
        ],
      ),
    );
  }
}

String get _insecureServer => tr(
  'Use an https:// address. Plain http:// works only for a server on this '
  'device or your local network.',
);

/// Asks for the token from ListenBrainz's settings page and, for another
/// server that speaks its language, the address.
class _ListenBrainzDialog extends StatefulWidget {
  const _ListenBrainzDialog({required this.server});

  final String server;

  @override
  State<_ListenBrainzDialog> createState() => _ListenBrainzDialogState();
}

class _ListenBrainzDialogState extends State<_ListenBrainzDialog> {
  final _token = TextEditingController();
  late final _server = TextEditingController(text: widget.server);
  String? _serverError;

  @override
  void dispose() {
    _token.dispose();
    _server.dispose();
    super.dispose();
  }

  void _submit() {
    final token = _token.text.trim();
    final server = _server.text.trim();
    if (token.isEmpty) return;
    final address = normalizeListenBrainzServer(server);
    final error = address == null
        ? tr('Enter an address that starts with http:// or https://.')
        : !listenBrainzServerSecure(address)
        ? _insecureServer
        : null;
    if (error != null) {
      setState(() => _serverError = error);
      return;
    }
    Navigator.pop(context, (token, server));
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text == null || text.isEmpty || !mounted) return;
    _token.text = text;
  }

  @override
  Widget build(BuildContext context) => NocDialogCard(
    title: tr('Connect ListenBrainz'),
    actions: [
      ListenableBuilder(
        listenable: _token,
        builder: (context, _) => PillButton(
          label: tr('Connect ListenBrainz'),
          filled: true,
          onTap: _token.text.trim().isEmpty ? null : _submit,
        ),
      ),
      PillButton(
        label: tr('Open ListenBrainz settings'),
        onTap: () => openSettingsLink(
          context,
          'https://listenbrainz.org/settings/',
          fallback: tr('Open listenbrainz.org/settings in a browser'),
        ),
      ),
      PillButton(label: tr('Cancel'), onTap: () => Navigator.pop(context)),
    ],
    children: [
      Text(
        tr('Paste the user token from your ListenBrainz settings page.'),
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      const SizedBox(height: 12),
      // The token is a password: it is hidden, and no keyboard learns it.
      TextField(
        controller: _token,
        autofocus: true,
        obscureText: true,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          labelText: tr('User token'),
          suffixIcon: IconButton(
            tooltip: tr('Paste'),
            icon: const LookIcon(CupertinoIcons.doc_on_clipboard),
            onPressed: _paste,
          ),
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _server,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: TextInputType.url,
        decoration: InputDecoration(
          labelText: tr('Server address (optional)'),
          errorText: _serverError,
          errorMaxLines: 4,
          helperText: tr(
            'Leave empty to use ListenBrainz, or enter the address of a '
            'compatible server.',
          ),
          helperMaxLines: 4,
        ),
        onChanged: (_) {
          if (_serverError != null) setState(() => _serverError = null);
        },
        onSubmitted: (_) => _submit(),
      ),
    ],
  );
}
