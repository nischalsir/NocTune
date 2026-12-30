// From Mornye (lib/widgets/app_snack_bar.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in this folder. Changed for NocTune:
// only the glass style is kept, and the messenger gives it to every message.

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_look.dart';
import '../spotiflac/mornye_chrome.dart';
import 'material/look_icon.dart';
import 'motion.dart';

/// Shows every message on the glass of the menus and dialogs. A new message
/// takes the place of the old one at once.
class GlassMessenger extends ScaffoldMessenger {
  const GlassMessenger({super.key, required super.child});

  @override
  ScaffoldMessengerState createState() => _GlassMessengerState();
}

class _GlassMessengerState extends ScaffoldMessengerState {
  @override
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showSnackBar(
    SnackBar snackBar, {
    AnimationStyle? snackBarAnimationStyle,
  }) {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    removeCurrentSnackBar();
    if (context.isMaterialLook) {
      return super.showSnackBar(
        SnackBar(
          content: snackBar.content,
          action: snackBar.action,
          duration: snackBar.duration,
          persist: false,
          showCloseIcon: true,
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        ),
        snackBarAnimationStyle: snackBarAnimationStyle,
      );
    }
    return super.showSnackBar(
      _GlassSnackBar(
        duration: snackBar.duration,
        reduceMotion: reduced,
        content: _GlassMessage(
          content: snackBar.content,
          action: snackBar.action,
          onClose: hideCurrentSnackBar,
        ),
      ),
      snackBarAnimationStyle:
          snackBarAnimationStyle ??
          (reduced
              ? const AnimationStyle(
                  duration: Duration.zero,
                  reverseDuration: Duration.zero,
                )
              : AnimationStyle(
                  duration: MotionPace.duration(
                    const Duration(milliseconds: 250),
                  ),
                  reverseDuration: MotionPace.duration(
                    const Duration(milliseconds: 150),
                  ),
                )),
    );
  }
}

class _GlassMessage extends StatelessWidget {
  const _GlassMessage({
    required this.content,
    required this.action,
    required this.onClose,
  });

  final Widget content;
  final SnackBarAction? action;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final action = this.action;
    return MornyeGlassPanel.overlay(
      radius: 24,
      // Messages have no modal scrim; let more of the page show through.
      tintOpacity: 0.48,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 6, 8, 6),
        child: DefaultTextStyle(
          style: theme.textTheme.bodyMedium!.copyWith(
            color: theme.colorScheme.onSurface,
            letterSpacing: 0,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final actionBelow =
                  action != null &&
                  (constraints.maxWidth < 280 ||
                      MediaQuery.textScalerOf(context).scale(14) > 18);
              final message = Row(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: content,
                    ),
                  ),
                  if (!actionBelow) ?action,
                  IconButton(
                    tooltip: MaterialLocalizations.of(context)
                        .closeButtonTooltip,
                    color: theme.colorScheme.onSurface,
                    onPressed: onClose,
                    icon: const LookIcon(CupertinoIcons.xmark, size: 16),
                  ),
                ],
              );
              return actionBelow
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        message,
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: action,
                        ),
                      ],
                    )
                  : message;
            },
          ),
        ),
      ),
    );
  }
}

class _GlassSnackBar extends SnackBar {
  const _GlassSnackBar({
    required super.content,
    required super.duration,
    required this.reduceMotion,
  }) : super(
         margin: const EdgeInsets.fromLTRB(20, 8, 20, 12),
         behavior: SnackBarBehavior.floating,
         backgroundColor: Colors.transparent,
         elevation: 0,
         clipBehavior: Clip.none,
         persist: false,
         showCloseIcon: false,
         padding: EdgeInsets.zero,
         shape: const RoundedRectangleBorder(
           borderRadius: BorderRadius.all(Radius.circular(24)),
         ),
       );

  final bool reduceMotion;

  @override
  SnackBar withAnimation(Animation<double> newAnimation, {Key? fallbackKey}) {
    // Keep the messenger's controller and timer, but replace Material's
    // opacity layer with movement so blur samples the page.
    return SnackBar(
      key: key ?? fallbackKey,
      duration: duration,
      persist: false,
      showCloseIcon: false,
      behavior: behavior,
      backgroundColor: backgroundColor,
      elevation: elevation,
      clipBehavior: clipBehavior,
      padding: padding,
      margin: margin,
      shape: shape,
      animation: const AlwaysStoppedAnimation(1),
      content: AnimatedBuilder(
        animation: newAnimation,
        child: content,
        builder: (context, child) => Transform.translate(
          offset: Offset(
            0,
            reduceMotion
                ? 0
                : 8 *
                      (1 -
                          MornyeMotion.fast.curve.transform(
                            newAnimation.value,
                          )),
          ),
          child: child,
        ),
      ),
    );
  }
}
