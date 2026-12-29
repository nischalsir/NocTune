import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/noc_palette.dart';
import 'user_profile.dart';

/// The listener's picture in a circle: the first letter of their name until
/// there is one, or a figure without a name.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.name,
    this.photoPath,
    this.photo,
    required this.size,
  });

  final String name;
  final String? photoPath;

  /// A picture that has been picked but not saved yet.
  final Uint8List? photo;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = context.noc;
    final initial = name.trim().characters.firstOrNull;
    final fallback = ColoredBox(
      color: Color.alphaBlend(
        palette.accent.withValues(alpha: 0.24),
        palette.glassSolid,
      ),
      child: Center(
        child: initial == null
            ? Icon(
                Icons.person_rounded,
                size: size * 0.55,
                color: palette.accent,
              )
            : Text(
                initial.toUpperCase(),
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: size * 0.42,
                  fontWeight: FontWeight.w600,
                  color: palette.accent,
                ),
              ),
      ),
    );
    final width = (size * MediaQuery.devicePixelRatioOf(context)).ceil();
    // The letter stays until the picture can be drawn, then it fades in.
    Widget reveal(BuildContext context, Widget child, int? frame, bool sync) =>
        sync
        ? child
        : Stack(
            fit: StackFit.expand,
            children: [
              fallback,
              AnimatedOpacity(
                opacity: frame == null ? 0 : 1,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                child: child,
              ),
            ],
          );
    return ExcludeSemantics(
      child: ClipOval(
        child: SizedBox.square(
          dimension: size,
          child: switch ((photo, photoPath)) {
            (final photo?, _) => Image.memory(
              photo,
              fit: BoxFit.cover,
              cacheWidth: width,
              frameBuilder: reveal,
              errorBuilder: (_, _, _) => fallback,
            ),
            (_, final path?) => Image.file(
              File(path),
              fit: BoxFit.cover,
              cacheWidth: width,
              frameBuilder: reveal,
              errorBuilder: (_, _, _) => fallback,
            ),
            _ => fallback,
          },
        ),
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
      tooltip: 'Settings',
      iconSize: 44,
      padding: const EdgeInsets.all(6),
      constraints: const BoxConstraints(minWidth: 56, minHeight: 56),
      onPressed: onTap,
      icon: ProfileAvatar(
        name: profile.name,
        photoPath: profile.photoPath,
        size: 44,
      ),
    );
  }
}
