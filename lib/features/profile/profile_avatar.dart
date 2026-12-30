import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_look.dart';
import '../../core/theme/noc_palette.dart';
import '../../core/tr.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/onboarding/onboarding_shapes.dart';
import 'user_profile.dart';

/// The size of the photo at the top of Settings, out of which the profile
/// opens.
const double settingsPhotoSize = 44;

/// The shape named [shape] for the photo, or null for a circle: while none
/// was chosen, for one this version does not know, and in the glass look.
SoftShape? profileShape(BuildContext context, String? shape) =>
    shape != null && context.isMaterialLook
    ? SoftShape.values.asNameMap()[shape]
    : null;

/// The listener's picture in a circle, or in the [UserProfile.shape] they
/// chose in the Material look.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.name,
    this.photoPath,
    this.photo,
    this.shape,
    required this.size,
  });

  final String name;
  final String? photoPath;
  final Uint8List? photo;
  final String? shape;
  final double size;

  @override
  Widget build(BuildContext context) {
    final outline = profileShape(context, shape);
    final picture = ProfilePicture(
      name: name,
      photoPath: photoPath,
      photo: photo,
      size: size,
    );
    return outline == null
        ? ClipOval(child: picture)
        : ClipPath(clipper: SoftShapeClipper(outline), child: picture);
  }
}

/// The listener's photo as a square: the first letter of their name until
/// there is one, or a figure without a name.
class ProfilePicture extends StatelessWidget {
  const ProfilePicture({
    super.key,
    required this.name,
    this.photoPath,
    this.photo,
    this.shownAt,
    required this.size,
  });

  final String name;
  final String? photoPath;

  /// The size the page below shows the photo at, which stands in at once.
  final double? shownAt;

  /// A picture that has been picked but not saved yet.
  final Uint8List? photo;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = context.noc;
    final scheme = Theme.of(context).colorScheme;
    final material = context.isMaterialLook;
    final ink = material ? scheme.onPrimaryContainer : palette.accent;
    final initial = name.trim().characters.firstOrNull;
    final fallback = ColoredBox(
      color: material
          ? scheme.primaryContainer
          : Color.alphaBlend(
              palette.accent.withValues(alpha: 0.24),
              palette.glassSolid,
            ),
      child: Center(
        child: initial == null
            ? LookIcon(CupertinoIcons.person, size: size * 0.55, color: ink)
            : Text(
                initial.toUpperCase(),
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: size * 0.42,
                  fontWeight: FontWeight.w600,
                  color: ink,
                ),
              ),
      ),
    );
    int decodeWidth(double size) =>
        (size * MediaQuery.devicePixelRatioOf(context)).ceil();
    // The letter stays until the picture can be drawn, then it fades in.
    ImageFrameBuilder reveal(Widget waiting) =>
        (context, child, frame, sync) => sync
        ? child
        : Stack(
            fit: StackFit.expand,
            children: [
              waiting,
              AnimatedOpacity(
                opacity: frame == null ? 0 : 1,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                child: child,
              ),
            ],
          );
    // Keeps the photo while it is decoded again for another size.
    Widget file(String path, double size, Widget waiting) => Image.file(
      File(path),
      fit: BoxFit.cover,
      gaplessPlayback: true,
      cacheWidth: decodeWidth(size),
      frameBuilder: reveal(waiting),
      errorBuilder: (_, _, _) => fallback,
    );
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: switch ((photo, photoPath)) {
          (final photo?, _) => Image.memory(
            photo,
            fit: BoxFit.cover,
            cacheWidth: decodeWidth(size),
            frameBuilder: reveal(fallback),
            errorBuilder: (_, _, _) => fallback,
          ),
          (_, final path?) => file(
            path,
            size,
            shownAt == null ? fallback : file(path, shownAt!, fallback),
          ),
          _ => fallback,
        },
      ),
    );
  }
}

/// The picture at the end of Home's title, which opens Settings.
class HomeProfileButton extends ConsumerWidget {
  const HomeProfileButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(userProfileProvider);
    return IconButton(
      tooltip: tr('Settings'),
      iconSize: 44,
      padding: const EdgeInsets.all(6),
      constraints: const BoxConstraints(minWidth: 56, minHeight: 56),
      onPressed: onTap,
      icon: ProfileAvatar(
        name: profile.name,
        photoPath: profile.photoPath,
        shape: profile.shape,
        size: 44,
      ),
    );
  }
}
