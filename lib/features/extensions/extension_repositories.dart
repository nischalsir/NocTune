// The repositories of extensions, kept as Mornye keeps them
// (lib/providers/repo_provider.dart and
// rust_backend/crates/extensions/src/repository),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: the built-in
// extensions stay with their own repository, and only the user's are kept
// here.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/tr.dart';
import 'extension_controller.dart';
import 'extension_models.dart';

/// Where the built-in extensions come from.
const _builtInOwner = 'mornyeapp/mornye-extension';

/// An extension as a repository lists it.
@immutable
class RepositoryExtension {
  const RepositoryExtension({
    required this.id,
    required this.name,
    required this.version,
    required this.downloadUrl,
    this.description = '',
    this.category = '',
    this.tags = const [],
    this.iconUrl = '',
    this.sha256 = '',
  });

  final String id;
  final String name;
  final String version;
  final String downloadUrl;
  final String description;
  final String category;
  final List<String> tags;
  final String iconUrl;

  /// What its download must add up to, where the repository says so.
  final String sha256;

  /// As it is shown before it is installed.
  InstalledExtension get preview => InstalledExtension(
    id: id,
    name: id,
    displayName: name,
    version: version,
    description: description,
    enabled: false,
    hasMetadataProvider: category == 'metadata' || category == 'integration',
    hasDownloadProvider: category == 'download',
    hasLyricsProvider: category == 'lyrics',
  );
}

@immutable
class ExtensionRepository {
  const ExtensionRepository(
    this.url, {
    this.name = '',
    this.extensions,
    this.error,
  });

  /// Where its registry.json is.
  final String url;
  final String name;

  /// Null until it has been read.
  final List<RepositoryExtension>? extensions;

  /// Why it couldn't be read the last time.
  final String? error;

  String get title => name.isEmpty ? repositoryName(url) : name;
}

/// What stops a repository from being added or read, in the user's words.
class RepositoryException implements Exception {
  const RepositoryException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The registry behind what was typed: a GitHub repository page becomes the
/// registry.json of [branch], any other address stays as it is.
///
/// Without a [branch], GitHub's own word for the main one is used.
Uri registryAddress(String input, {String branch = 'HEAD'}) {
  final uri = Uri.tryParse(input.trim());
  if (uri == null || !uri.isScheme('https') || uri.host.isEmpty) {
    throw RepositoryException(
      tr(
        'This is not a repository address. Paste the full link, starting with '
        'https://',
      ),
    );
  }
  if (uri.host.toLowerCase() != 'github.com' &&
      uri.host.toLowerCase() != 'www.github.com') {
    return uri;
  }
  final path = uri.pathSegments.where((part) => part.isNotEmpty).toList();
  if (path.length < 2) {
    throw RepositoryException(
      tr(
        'Paste the link of a repository, such as https://github.com/user/repo',
      ),
    );
  }
  final repository = path[1].endsWith('.git')
      ? path[1].substring(0, path[1].length - 4)
      : path[1];
  return Uri.https(
    'raw.githubusercontent.com',
    '/${path[0]}/$repository/$branch/registry.json',
  );
}

/// The name of a repository that gives itself none: its owner and name on
/// GitHub, else its address.
String repositoryName(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return url;
  final path = uri.pathSegments.where((part) => part.isNotEmpty).toList();
  if (uri.host == 'raw.githubusercontent.com' && path.length >= 2) {
    return '${path[0]}/${path[1]}';
  }
  if (path.isNotEmpty && path.last == 'registry.json') path.removeLast();
  return [uri.host, ...path].join('/');
}

/// Reads a registry. Entries this app can't run, or whose download can't be
/// trusted to be what they say, are left out.
({String name, List<RepositoryExtension> extensions}) parseRegistry(
  List<int> body,
) {
  final text = utf8.decode(body, allowMalformed: true);
  final Object? data;
  try {
    data = jsonDecode(text);
  } on FormatException {
    throw RepositoryException(
      text.trimLeft().startsWith('<')
          ? tr(
              'This is a web page, not a repository. Paste the link of a '
              'registry.json, or of a GitHub repository that has one.',
            )
          : tr("The repository's list can't be read"),
    );
  }
  if (data is! Map || data['extensions'] is! List) {
    throw RepositoryException(tr("The repository's list can't be read"));
  }
  final seen = <String>{};
  final extensions = <RepositoryExtension>[];
  for (final entry in data['extensions'] as List) {
    if (entry is! Map) continue;
    String text(List<String> keys) {
      for (final key in keys) {
        if (entry[key] case final String value when value.trim().isNotEmpty) {
          return value.trim();
        }
      }
      return '';
    }

    final runtime = text(['runtime']).toLowerCase();
    if (runtime.isNotEmpty && runtime != 'javascript') continue;
    final id = text(['id', 'name']);
    final url = text(['download_url', 'downloadUrl']);
    if (id.isEmpty || !(Uri.tryParse(url)?.isScheme('https') ?? false)) {
      continue;
    }
    final listed = text(['sha256', 'checksum_sha256', 'checksumSha256'])
        .toLowerCase();
    final sum = listed.startsWith('sha256:') ? listed.substring(7) : listed;
    if (sum.isNotEmpty && !RegExp(r'^[0-9a-f]{64}$').hasMatch(sum)) continue;
    if (!seen.add(id)) continue;
    final name = text(['display_name', 'displayName', 'name']);
    extensions.add(
      RepositoryExtension(
        id: id,
        name: name.isEmpty ? id : name,
        version: text(['version']),
        downloadUrl: url,
        description: text(['description']),
        category: text(['category']).toLowerCase(),
        tags: [
          if (entry['tags'] case final List<Object?> tags)
            for (final tag in tags)
              if (tag is String) tag.trim().toLowerCase(),
        ],
        iconUrl: switch (text(['icon_url', 'iconUrl'])) {
          final url when Uri.tryParse(url)?.isScheme('https') ?? false => url,
          _ => '',
        },
        sha256: sum,
      ),
    );
  }
  final name = data['name'];
  return (name: name is String ? name.trim() : '', extensions: extensions);
}

/// Gets what is at an address.
typedef RegistryFetch = Future<List<int>> Function(Uri url);

const _mostBytes = 2 * 1024 * 1024;

Future<List<int>> _fetchRegistry(Uri url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final response = await (await client.getUrl(url)).close();
    if (response.redirects.any((r) => r.location.isScheme('http'))) {
      throw RepositoryException(tr('Its address is not secure'));
    }
    if (response.statusCode == HttpStatus.notFound) {
      throw RepositoryException(tr('There is no registry.json there'));
    }
    if (response.statusCode != HttpStatus.ok) {
      throw RepositoryException(
        tr('It answered with {statusCode}', {
          'statusCode': response.statusCode,
        }),
      );
    }
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 10))) {
      bytes.addAll(chunk);
      if (bytes.length > _mostBytes) {
        throw RepositoryException(tr('Its list is too large'));
      }
    }
    return bytes;
  } finally {
    client.close(force: true);
  }
}

/// Replaced in tests.
final registryFetchProvider = Provider<RegistryFetch>((ref) => _fetchRegistry);

/// The repositories the user added, in the order they did. The first that
/// lists an extension is the one it comes from.
class ExtensionRepositories extends Notifier<List<ExtensionRepository>> {
  static const key = 'extension_repositories';

  @override
  List<ExtensionRepository> build() => [
    for (final url
        in ref.watch(sharedPreferencesProvider).getStringList(key) ??
            const <String>[])
      ExtensionRepository(url),
  ];

  Future<ExtensionRepository> _read(String url) async {
    final body = await ref
        .read(registryFetchProvider)(Uri.parse(url))
        .timeout(const Duration(seconds: 20));
    final (:name, :extensions) = parseRegistry(body);
    return ExtensionRepository(url, name: name, extensions: extensions);
  }

  static String _reason(Object error) => error is RepositoryException
      ? error.message
      : tr("It couldn't be reached. Check the link and your connection.");

  /// Reads every repository again. One that can't be read keeps what it
  /// listed before.
  Future<void> refresh() async {
    if (state.isEmpty) return;
    final read = {
      for (final fresh in await Future.wait([
        for (final repository in state)
          _read(repository.url).catchError(
            (Object error) => ExtensionRepository(
              repository.url,
              name: repository.name,
              extensions: repository.extensions,
              error: _reason(error),
            ),
          ),
      ]))
        fresh.url: fresh,
    };
    if (!ref.mounted) return;
    // One may have been added or removed meanwhile.
    state = [for (final old in state) read[old.url] ?? old];
    await _tell();
  }

  /// Adds the repository at [input], which has to be readable. Throws a
  /// [RepositoryException] that says what is wrong with it.
  Future<void> add(String input) async {
    final url = registryAddress(input).toString();
    if (url.toLowerCase().contains('/$_builtInOwner/')) {
      throw RepositoryException(
        tr("NocTune's extensions already come from this repository"),
      );
    }
    bool known() => state.any((repository) => repository.url == url);
    final already = RepositoryException(tr('This repository is already added'));
    if (known()) throw already;
    final ExtensionRepository repository;
    try {
      repository = await _read(url);
    } on Object catch (error) {
      throw RepositoryException(_reason(error));
    }
    if (known()) throw already;
    await _keep([...state, repository]);
  }

  Future<void> remove(String url) => _keep([
    for (final repository in state)
      if (repository.url != url) repository,
  ]);

  Future<void> _keep(List<ExtensionRepository> repositories) async {
    state = repositories;
    await ref.read(sharedPreferencesProvider).setStringList(key, [
      for (final repository in repositories) repository.url,
    ]);
    await _tell();
  }

  Future<void> _tell() =>
      ref.read(extensionControllerProvider.notifier).setRepositoryExtensions([
        for (final (extension: entry, repository: _) in _offered(state))
          {
            'id': entry.id,
            'version': entry.version,
            'downloadUrl': entry.downloadUrl,
            'sha256': entry.sha256,
          },
      ]);
}

final extensionRepositoriesProvider =
    NotifierProvider<ExtensionRepositories, List<ExtensionRepository>>(
      ExtensionRepositories.new,
    );

typedef OfferedExtension = ({RepositoryExtension extension, String repository});

/// What [repositories] add to the built-in extensions, each once.
List<OfferedExtension> _offered(List<ExtensionRepository> repositories) {
  final seen = {
    for (final builtIn in kPreinstalledMornyeExtensions) builtIn.id,
  };
  return [
    for (final repository in repositories)
      for (final extension
          in repository.extensions ?? const <RepositoryExtension>[])
        if (seen.add(extension.id))
          (extension: extension, repository: repository.title),
  ];
}

final offeredExtensionsProvider = Provider<List<OfferedExtension>>(
  (ref) => _offered(ref.watch(extensionRepositoriesProvider)),
);
