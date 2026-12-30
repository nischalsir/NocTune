// From Mornye (lib/services/apk_downloader.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune: where
// the files lie, what is there already is used, and Android installs through
// UpdateChannel.kt.

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../core/app_log.dart';

const _tag = 'Update';

typedef ProgressCallback = void Function(int received, int total);

class ApkDownloader {
  static const _streamIdleTimeout = Duration(seconds: 60);
  static const _progressInterval = Duration(milliseconds: 500);

  static Future<String?> downloadApk({
    required String url,
    required String version,
    String? expectedSha256,
    ProgressCallback? onProgress,
    http.Client? client,
    Directory? downloadDirectory,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https') {
      AppLog.instance.error(
        _tag,
        'Refusing to download from invalid or non-HTTPS URL',
      );
      return null;
    }

    final ownedClient = client == null;
    final effectiveClient = client ?? http.Client();
    IOSink? sink;

    try {
      final dir = downloadDirectory ?? await _directory();
      await dir.create(recursive: true);

      final finalFile = _apkFile(dir, version);
      if (await _isWhole(finalFile, expectedSha256)) return finalFile.path;
      final partFile = File('${finalFile.path}.part');
      final metadataFile = File('${partFile.path}.json');
      final metadata = await _readResumeMetadata(metadataFile);

      var resumeOffset = 0;
      if (await partFile.exists() && metadata?['url'] == url) {
        resumeOffset = await partFile.length();
      } else {
        if (await partFile.exists()) await partFile.delete();
        if (await metadataFile.exists()) await metadataFile.delete();
      }

      final request = http.Request('GET', uri);
      if (resumeOffset > 0) {
        request.headers['Range'] = 'bytes=$resumeOffset-';
        final etag = metadata?['etag']?.toString() ?? '';
        if (etag.isNotEmpty) request.headers['If-Range'] = etag;
      }

      final response = await effectiveClient
          .send(request)
          .timeout(const Duration(seconds: 30));
      final isResume = resumeOffset > 0 && response.statusCode == 206;
      if (response.statusCode == 206 &&
          !_contentRangeStartsAt(response, resumeOffset)) {
        AppLog.instance.warning(
          _tag,
          'Server returned an invalid Content-Range; clearing partial',
        );
        await _discardPartial(partFile, metadataFile);
        return null;
      }
      if (response.statusCode == 416) {
        AppLog.instance.warning(
          _tag,
          'Server rejected the saved download range; clearing partial',
        );
        await _discardPartial(partFile, metadataFile);
        return null;
      }
      if (response.statusCode != 200 && response.statusCode != 206) {
        AppLog.instance.error(
          _tag,
          'Failed to download: ${response.statusCode}',
        );
        return null;
      }

      if (!isResume) resumeOffset = 0;
      final total = _responseTotalBytes(response, resumeOffset);
      await metadataFile.writeAsString(
        jsonEncode({
          'url': url,
          'etag': response.headers['etag'] ?? '',
          'total': total,
        }),
        flush: true,
      );

      sink = partFile.openWrite(
        mode: isResume ? FileMode.append : FileMode.writeOnly,
      );
      var received = resumeOffset;
      var reported = received;
      final progressClock = Stopwatch()..start();
      onProgress?.call(received, total);
      await for (final chunk in response.stream.timeout(_streamIdleTimeout)) {
        sink.add(chunk);
        received += chunk.length;
        if (progressClock.elapsed >= _progressInterval) {
          onProgress?.call(received, total);
          reported = received;
          progressClock.reset();
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      // Always deliver the final byte count, including unknown-length streams,
      // without leaving a trailing timer that could outlive the download.
      if (received != reported) onProgress?.call(received, total);

      if (total > 0 && received != total) {
        AppLog.instance.warning(
          _tag,
          'Incomplete APK download: $received/$total bytes',
        );
        return null;
      }
      if (!await _looksLikeApk(partFile)) {
        AppLog.instance.error(
          _tag,
          'Downloaded update is not a valid APK/ZIP payload',
        );
        await _discardPartial(partFile, metadataFile);
        return null;
      }

      final expected = expectedSha256?.trim().toLowerCase() ?? '';
      if (expected.isNotEmpty) {
        if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(expected)) {
          AppLog.instance.error(
            _tag,
            'Release supplied an invalid SHA-256 digest',
          );
          await _discardPartial(partFile, metadataFile);
          return null;
        }
        final actual = await _hashApk(partFile);
        if (actual != expected) {
          AppLog.instance.error(_tag, 'APK SHA-256 verification failed');
          await _discardPartial(partFile, metadataFile);
          return null;
        }
      }

      if (await finalFile.exists()) await finalFile.delete();
      await partFile.rename(finalFile.path);
      if (await metadataFile.exists()) await metadataFile.delete();
      AppLog.instance.info(
        _tag,
        'Downloaded verified update to ${finalFile.path}'
        '${expected.isEmpty ? ' (release digest unavailable)' : ''}',
      );
      return finalFile.path;
    } catch (e) {
      AppLog.instance.error(_tag, 'Update download paused after error: $e');
      return null;
    } finally {
      try {
        await sink?.close();
      } catch (error) {
        AppLog.instance.warning(
          _tag,
          'Failed to close partial update file: $error',
        );
      } finally {
        if (ownedClient) effectiveClient.close();
      }
    }
  }

  /// Where Android's installer may read them, and Android may clear them.
  static Future<Directory> _directory() async =>
      Directory('${(await getTemporaryDirectory()).path}/updates');

  /// Whether [file] was downloaded before, and is what [expectedSha256] says.
  static Future<bool> _isWhole(File file, String? expectedSha256) async =>
      expectedSha256 != null &&
      await file.exists() &&
      await _hashApk(file) == expectedSha256.toLowerCase();

  /// The file of [version] where it is there already, whole.
  static Future<String?> finished({
    required String version,
    required String? sha256,
  }) async {
    final file = _apkFile(await _directory(), version);
    return await _isWhole(file, sha256) ? file.path : null;
  }

  /// Deletes the files of all versions but [keep].
  static Future<void> clean({String? keep}) async {
    final directory = await _directory();
    if (!await directory.exists()) return;
    final kept = keep == null ? null : _apkFile(directory, keep).path;
    await for (final file in directory.list()) {
      if (kept == null || !file.path.startsWith(kept)) await file.delete();
    }
  }

  static File _apkFile(Directory directory, String version) {
    final safeVersion = version.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    return File(
      '${directory.path}${Platform.pathSeparator}NocTune-$safeVersion.apk',
    );
  }

  /// How much of [version] an earlier download from [url] has left behind,
  /// which the next one goes on from.
  static Future<int> keptBytes({
    required String url,
    required String version,
    Directory? downloadDirectory,
  }) async {
    try {
      final dir = downloadDirectory ?? await _directory();
      final part = File('${_apkFile(dir, version).path}.part');
      final metadata = await _readResumeMetadata(File('${part.path}.json'));
      return metadata?['url'] == url && await part.exists()
          ? await part.length()
          : 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<String> _hashApk(File file) {
    final path = file.path;
    return Isolate.run(() => _hash(path));
  }

  static Future<String> _hash(String path) async =>
      '${await sha256.bind(File(path).openRead()).first}';

  static Future<Map<String, dynamic>?> _readResumeMetadata(File file) async {
    try {
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  static bool _contentRangeStartsAt(
    http.StreamedResponse response,
    int expected,
  ) {
    final value = response.headers['content-range'] ?? '';
    final match = RegExp(r'^bytes (\d+)-(\d+)/(\d+|\*)$').firstMatch(value);
    return match != null && int.tryParse(match.group(1)!) == expected;
  }

  static int _responseTotalBytes(
    http.StreamedResponse response,
    int resumeOffset,
  ) {
    final range = response.headers['content-range'] ?? '';
    final match = RegExp(r'/([0-9]+)$').firstMatch(range);
    final rangeTotal = match == null ? null : int.tryParse(match.group(1)!);
    return rangeTotal ??
        ((response.contentLength ?? 0) > 0
            ? resumeOffset + response.contentLength!
            : 0);
  }

  static Future<bool> _looksLikeApk(File file) async {
    try {
      if (await file.length() < 4) return false;
      final header = await file
          .openRead(0, 4)
          .fold<List<int>>(<int>[], (bytes, chunk) => bytes..addAll(chunk));
      return header.length == 4 &&
          header[0] == 0x50 &&
          header[1] == 0x4b &&
          header[2] == 0x03 &&
          header[3] == 0x04;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _discardPartial(File part, File metadata) async {
    if (await part.exists()) await part.delete();
    if (await metadata.exists()) await metadata.delete();
  }
}
