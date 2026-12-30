// From Mornye (lib/screens/settings/profile/profile_photo.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in lib/third_party/mornye. Changed for NocTune:
// its own names and imports.

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../user_profile.dart';

/// The largest photo that is read, before it is made smaller.
const _largestPhoto = 20 * 1024 * 1024;

/// A photo from the device, made ready for the profile; null when none was
/// chosen. Throws for a file that is too large or no image.
Future<Uint8List?> pickProfilePhoto() async {
  final picked = await FilePicker.pickFile(
    type: FileType.image,
    darwinOptions: const DarwinOptions(
      assetRepresentationMode: DarwinAssetRepresentationMode.compatible,
    ),
  );
  if (picked == null) return null;
  if ((await picked.length() ?? 0) > _largestPhoto) {
    throw const FormatException('Photo too large');
  }
  return prepareProfilePhoto(await picked.readAsBytes());
}
