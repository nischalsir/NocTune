// From Mornye (lib/widgets/app_alert_dialog.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune:
// only the phone's glass dialog, with NocTune's buttons and text fields.

import 'package:flutter/cupertino.dart'
    show CupertinoDynamicColor, kCupertinoModalBarrierColor;
import 'package:flutter/material.dart';

import '../../third_party/mornye/motion.dart';
import '../../third_party/spotiflac/mornye_chrome.dart';
import '../../third_party/spotiflac/mornye_theme.dart';
import '../theme/mornye_text_theme.dart';
import 'pill_button.dart';

/// Presents [builder]'s content as a popup over a dimmed page. It springs to
/// its size; with reduced motion on it is simply there.
Future<T?> showNocDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool dismissible = true,
}) {
  final navigator = Navigator.of(context, rootNavigator: true);
  // The player is dark whatever the app's theme is, and so are its dialogs.
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  final still = MediaQuery.disableAnimationsOf(context);
  return navigator.push(
    RawDialogRoute<T>(
      barrierDismissible: dismissible,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: CupertinoDynamicColor.resolve(
        kCupertinoModalBarrierColor,
        context,
      ),
      transitionDuration: still ? Duration.zero : MornyeMotion.fast.duration,
      pageBuilder: (context, _, _) => themes.wrap(
        PopScope(
          canPop: dismissible,
          child: SafeArea(child: Builder(builder: builder)),
        ),
      ),
      transitionBuilder: (context, animation, _, child) => still
          ? child
          : ScaleTransition(
              scale: Tween<double>(begin: 0.96, end: 1).animate(
                CurvedAnimation(
                  parent: animation,
                  curve: MornyeMotion.fast.curve,
                  reverseCurve: MornyeMotion.fast.leaving,
                ),
              ),
              child: child,
            ),
    ),
  );
}

/// The popup card: a headline, content and stacked actions, which are
/// [PillButton]s like the rest of the app's buttons.
class NocDialogCard extends StatelessWidget {
  const NocDialogCard({
    super.key,
    required this.title,
    required this.children,
    required this.actions,
  });

  final String title;
  final List<Widget> children;

  /// Buttons, most important first. They are stacked full-width.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => MornyeType(
    child: Builder(
      builder: (context) {
        final theme = Theme.of(context);
        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: MornyeGlassPanel.overlay(
              child: Material(
                type: MaterialType.transparency,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Semantics(
                                header: true,
                                child: Text(
                                  title,
                                  style: theme.textTheme.titleLarge,
                                ),
                              ),
                              const SizedBox(height: 10),
                              _content(context, theme),
                            ],
                          ),
                        ),
                      ),
                      for (final (index, action) in actions.indexed) ...[
                        if (index > 0) const SizedBox(height: 8),
                        action,
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );

  Widget _content(BuildContext context, ThemeData theme) => Theme(
    data: theme.copyWith(
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: MornyeTheme.controlFill(context),
        border: UnderlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
    ),
    child: DefaultTextStyle.merge(
      style: theme.textTheme.bodyLarge?.copyWith(height: 1.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    ),
  );
}
