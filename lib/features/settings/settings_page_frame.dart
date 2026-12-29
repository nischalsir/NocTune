import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mornye_text_theme.dart';
import '../../core/theme/noc_palette.dart';
import '../../core/widgets/noc_backdrop.dart';
import '../../third_party/mornye/page_sheet.dart';
import '../../third_party/mornye/page_sheet_header.dart';
import '../home/home_shelves.dart';
import 'settings_controller.dart';

/// The page every part of Settings is on. In the Settings sheet it has the
/// sheet's header and grouped background; opened from elsewhere, such as the
/// equaliser from the player, it has a large title over the app's own.
class SettingsPageFrame extends ConsumerWidget {
  const SettingsPageFrame({
    super.key,
    required this.title,
    this.actions = const [],
    this.children = const [],
    this.slivers = const [],
    this.onRefresh,
  });

  final String title;

  /// Round glass buttons at the end of the header.
  final List<Widget> actions;

  /// All built at once, so a search can lead to any of them.
  final List<Widget> children;

  /// After [children], for a list too long for that.
  final List<Widget> slivers;

  /// Adds a pull down at the top of the page that reads it again.
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inSheet = MornyePageSheetScope.maybeOf(context) != null;
    final theme = _settingsTheme(
      context,
      clarity: ref.watch(
        settingsProvider.select((s) => s.navigationGlassClarity),
      ),
      inSheet: inSheet,
    );
    final inset = MediaQuery.paddingOf(context);
    Widget list = CustomScrollView(
      physics: onRefresh == null ? null : const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (inSheet)
          MornyePageSheetHeader(title: title, actions: actions)
        else
          SliverToBoxAdapter(
            child: _LargeTitle(title: title, top: inset.top),
          ),
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
        ...slivers,
        SliverToBoxAdapter(child: SizedBox(height: inset.bottom + 32)),
      ],
    );
    if (onRefresh case final onRefresh?) {
      list = RefreshIndicator.adaptive(onRefresh: onRefresh, child: list);
    }
    // A Scaffold of its own, so messages show over the page rather than
    // behind the sheet.
    final page = Scaffold(
      backgroundColor: inSheet
          ? theme.scaffoldBackgroundColor
          : Colors.transparent,
      body: inSheet
          ? list
          : Stack(
              children: [
                list,
                if (Navigator.of(context).canPop())
                  Positioned(
                    top: inset.top + 8,
                    left: homeInset,
                    child: HomeRoundButton(
                      CupertinoIcons.back,
                      label: 'Back',
                      onTap: () => Navigator.of(context).maybePop(),
                      blurBackdrop: true,
                    ),
                  ),
                if (actions.isNotEmpty)
                  Positioned(
                    top: inset.top + 8,
                    right: homeInset,
                    child: Row(spacing: 8, children: actions),
                  ),
              ],
            ),
    );
    return Theme(
      data: theme,
      child: inSheet ? page : NocBackdrop(child: page),
    );
  }
}

ThemeData _settingsTheme(
  BuildContext context, {
  required double clarity,
  required bool inSheet,
}) {
  final app = Theme.of(context);
  final base = mornyeGlassTheme(app, glassClarity: clarity);
  final dark = app.brightness == Brightness.dark;
  final background = mornyePageSheetColor(context);
  return base.copyWith(
    scaffoldBackgroundColor: background,
    // As under the app's own pages: a dialog or a snack bar looks the same
    // wherever it is opened from.
    snackBarTheme: app.snackBarTheme,
    inputDecorationTheme: app.inputDecorationTheme,
    colorScheme: base.colorScheme.copyWith(
      surface: background,
      surfaceContainer: !inSheet
          ? context.noc.glassSolid
          : dark
          ? const Color(0xff2c2c2e)
          : Colors.white,
      outlineVariant: dark && inSheet ? const Color(0xff48484a) : null,
    ),
  );
}

class _LargeTitle extends StatelessWidget {
  const _LargeTitle({required this.title, required this.top});

  final String title;
  final double top;

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    return Padding(
      padding: EdgeInsets.fromLTRB(homeInset, top + (canPop ? 64 : 16), 72, 12),
      child: Semantics(
        header: true,
        child: Text(title, style: Theme.of(context).textTheme.headlineMedium),
      ),
    );
  }
}

/// Opens a page of Settings over the one [context] is on.
Future<void> openSettingsPage(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

/// Shows [message] at the foot of the page.
void showSettingsMessage(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
