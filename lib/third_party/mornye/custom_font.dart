// From Mornye (lib/services/custom_font_service.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// the font is checked in Dart only, and one folder is given by the app.

import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Copies an imported font into the app's storage, so it stays when the file
/// it came from goes.
abstract final class CustomFont {
  static const maxBytes = 10 * 1024 * 1024;
  static final _id = RegExp(r'^[a-f0-9]{64}$');

  static Future<File> _file(String id) async => File(
    p.join(
      (await getApplicationSupportDirectory()).path,
      'custom_fonts',
      '$id.font',
    ),
  );

  /// Throws a [FormatException] for anything but a whole TTF or OTF file.
  static void validate(Uint8List bytes) {
    if (bytes.length < 12 || bytes.length > maxBytes) {
      throw const FormatException('Invalid font size');
    }
    final data = ByteData.sublistView(bytes);
    final signature = data.getUint32(0);
    if (signature != 0x00010000 && signature != 0x4f54544f) {
      throw const FormatException('Expected a TTF or OTF font');
    }
    final count = data.getUint16(4);
    if (count == 0 || 12 + count * 16 > bytes.length) {
      throw const FormatException('Invalid font table directory');
    }
    for (var i = 0; i < count; i++) {
      final table = 12 + i * 16;
      final offset = data.getUint32(table + 8);
      final length = data.getUint32(table + 12);
      if (offset > bytes.length || length > bytes.length - offset) {
        throw const FormatException('Truncated font table');
      }
    }
  }

  static String _checked(Uint8List bytes) {
    validate(bytes);
    return sha256.convert(bytes).toString();
  }

  static Future<String> _load(String id, Uint8List bytes) async {
    final family = 'ImportedFont_$id';
    await (FontLoader(
      family,
    )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    return family;
  }

  /// Keeps [bytes] and returns the id the font is found by again.
  static Future<String> import(Uint8List bytes) async {
    if (bytes.length > maxBytes) {
      throw const FormatException('Font exceeds import limit');
    }
    final id = await Isolate.run(() => _checked(bytes));
    await _load(id, bytes);
    final file = await _file(id);
    if (!await file.exists()) {
      await file.parent.create(recursive: true);
      final part = File('${file.path}.part');
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(file.path);
    }
    return id;
  }

  /// The family of an earlier import, or null when it is gone or broken.
  static Future<String?> restore(String id) async {
    if (!_id.hasMatch(id)) return null;
    try {
      final bytes = await (await _file(id)).readAsBytes();
      if (await Isolate.run(() => _checked(bytes)) != id) return null;
      return await _load(id, bytes);
    } on Exception {
      return null;
    }
  }
}
