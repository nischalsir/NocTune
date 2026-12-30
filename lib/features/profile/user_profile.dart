import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../app/providers.dart';

/// The listener's own name and picture. Both stay on the device.
///
/// [UserProfile.shape] names the outline of the picture in the Material look,
/// where it was chosen: a circle until then.
typedef UserProfile = ({String name, String? photoPath, String? shape});

final userProfileProvider = NotifierProvider<UserProfileNotifier, UserProfile>(
  UserProfileNotifier.new,
);

class UserProfileNotifier extends Notifier<UserProfile> {
  static const _key = 'user_profile';

  /// Beside the covers, in the folder the system keeps for the app.
  Directory get _directory => Directory(
    p.join(p.dirname(ref.read(appPathsProvider).coverDir), 'profile'),
  );

  @override
  UserProfile build() {
    final stored = ref.watch(sharedPreferencesProvider).getString(_key);
    if (stored == null) return (name: '', photoPath: null, shape: null);
    final data = jsonDecode(stored) as Map<String, dynamic>;
    // Only the file's name is kept: iOS moves the app's folder on an update.
    final photo = data['photo'] as String?;
    return (
      name: data['name'] as String,
      photoPath: photo == null ? null : p.join(_directory.path, photo),
      shape: data['shape'] as String?,
    );
  }

  /// Saves the [name], and [photo] as a PNG if there is a new one. Without a
  /// [shape] the picture keeps the one it has.
  Future<void> save({
    required String name,
    Uint8List? photo,
    bool removePhoto = false,
    String? shape,
  }) async {
    final previous = state.photoPath;
    final outline = shape ?? state.shape;
    var path = removePhoto ? null : previous;
    if (photo != null) {
      await _directory.create(recursive: true);
      // A new name each time, so the old picture is never shown from memory.
      final file = File(
        p.join(
          _directory.path,
          'avatar-${DateTime.now().microsecondsSinceEpoch}.png',
        ),
      );
      await file.writeAsBytes(photo, flush: true);
      path = file.path;
    }
    await ref
        .read(sharedPreferencesProvider)
        .setString(
          _key,
          jsonEncode({
            'name': name.trim(),
            'photo': path == null ? null : p.basename(path),
            'shape': outline,
          }),
        );
    state = (name: name.trim(), photoPath: path, shape: outline);
    if (previous != null && previous != path) {
      try {
        await File(previous).delete();
      } on FileSystemException {
        // The new profile is saved; an old file left behind does no harm.
      }
    }
  }
}

/// [bytes], a picture of any size, as a PNG no larger than a profile picture
/// is ever shown. Throws when it is not a picture.
Future<Uint8List> prepareProfilePhoto(Uint8List bytes) async {
  const largest = 512;
  final codec = await ui.instantiateImageCodecWithSize(
    await ui.ImmutableBuffer.fromUint8List(bytes),
    getTargetSize: (width, height) {
      if (width <= largest && height <= largest) {
        return const ui.TargetImageSize();
      }
      return width > height
          ? const ui.TargetImageSize(width: largest)
          : const ui.TargetImageSize(height: largest);
    },
  );
  try {
    final image = (await codec.getNextFrame()).image;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return png!.buffer.asUint8List();
  } finally {
    codec.dispose();
  }
}
