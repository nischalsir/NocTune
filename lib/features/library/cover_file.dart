import 'dart:io';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

/// The picture at [path], a file or a web address; null without one.
ImageProvider? coverImage(String? path) => switch (path) {
  null || '' => null,
  final path when path.startsWith('http') => NetworkImage(path),
  final path => FileImage(File(path)),
};

/// The kind of picture [bytes] hold, as its usual ending and its MIME type.
({String extension, String mimeType}) pictureFormat(Uint8List bytes) {
  bool starts(List<int> magic, [int at = 0]) =>
      bytes.length >= at + magic.length &&
      listEquals(bytes.sublist(at, at + magic.length), magic);
  if (starts(const [0x89, 0x50, 0x4E, 0x47])) {
    return (extension: 'png', mimeType: 'image/png');
  }
  if (starts('RIFF'.codeUnits) && starts('WEBP'.codeUnits, 8)) {
    return (extension: 'webp', mimeType: 'image/webp');
  }
  return (extension: 'jpg', mimeType: 'image/jpeg');
}

/// The front cover in the audio file at [path], as large as it is there.
Uint8List? _coverIn(String path) {
  final pictures = readMetadata(File(path), getImage: true).pictures;
  if (pictures.isEmpty) return null;
  final front = pictures.firstWhere(
    (picture) => picture.pictureType == PictureType.coverFront,
    orElse: () => pictures.first,
  );
  return front.bytes.isEmpty ? null : front.bytes;
}

/// The largest picture there is of a cover: the one in [songFile], else the
/// one at [cover], a file or a web address. Null where there is none.
///
/// The library's own covers are shrunk to what its pages show.
Future<Uint8List?> loadFullCover({String? cover, String? songFile}) async {
  if (songFile != null && songFile.startsWith('/')) {
    try {
      final bytes = await compute(_coverIn, songFile);
      if (bytes != null) return bytes;
    } on Object {
      // A file whose tags can't be read may still have a cover beside it.
    }
  }
  if (cover == null || cover.isEmpty) return null;
  try {
    if (!cover.startsWith('http')) return await File(cover).readAsBytes();
    final client = HttpClient();
    try {
      final response = await (await client.getUrl(Uri.parse(cover))).close();
      return response.statusCode == HttpStatus.ok
          ? await consolidateHttpClientResponseBytes(response)
          : null;
    } finally {
      client.close();
    }
  } on IOException {
    return null;
  }
}

/// [name] without what a file name can't hold.
String safeFileName(String name, {required String otherwise}) {
  final safe = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
  return safe.isEmpty ? otherwise : safe;
}

/// Lets the user save [picture] as [name] where they like. False if they
/// backed out.
Future<bool> savePicture(Uint8List picture, String name) async {
  final format = pictureFormat(picture);
  return await FilePicker.saveFile(
        fileName:
            '${safeFileName(name, otherwise: 'cover')}.${format.extension}',
        bytes: picture,
        mimeType: format.mimeType,
      ) !=
      null;
}

/// Hands [picture] to another app under [name].
Future<void> sharePicture(Uint8List picture, String name) async {
  final format = pictureFormat(picture);
  final folder = await Directory.systemTemp.createTemp('share_cover_');
  try {
    final file = File(
      p.join(
        folder.path,
        '${safeFileName(name, otherwise: 'cover')}.${format.extension}',
      ),
    );
    await file.writeAsBytes(picture);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: format.mimeType)],
        text: name,
      ),
    );
  } finally {
    await folder.delete(recursive: true);
  }
}
