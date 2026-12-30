
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_look.dart';
import '../../core/theme/mornye_text_theme.dart';
import '../../core/theme/noc_palette.dart';
import '../../core/theme/theme_glide.dart';
import '../../core/tr.dart';
import '../../core/widgets/noc_backdrop.dart';
import '../../third_party/mornye/material/app_icon_button.dart';
import '../../third_party/mornye/material/app_sliver_header.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/material/settings_part_scope.dart';
import '../../third_party/mornye/material/steady_page_route.dart';
import '../../third_party/mornye/page_sheet.dart';
import '../../third_party/mornye/page_sheet_header.dart';
import '../../third_party/mornye/settings_rows.dart';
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
    this.controller,
    this.closes = false,
    this.header,
  });

  final String title;

  /// Drawn in place of the title and [actions], for a page that is a tab.
  final Widget? header;

  /// Round glass buttons at the end of the header.
  final List<Widget> actions;

  /// All built at once, so a search can lead to any of them.
  final List<Widget> children;

  /// After [children], for a list too long for that.
  final List<Widget> slivers;

  /// Adds a pull down at the top of the page that reads it again.
  final Future<void> Function()? onRefresh;

  final ScrollController? controller;

  /// The way back is a cross, while it ends a selection rather than the page.
  final bool closes;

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
    if (SettingsPartScope.maybeOf(context) case final part?) {
      return Theme(
        data: theme,
        child: _PartSlivers(part: part, children: children, slivers: slivers),
      );
    }
    final inset = MediaQuery.paddingOf(context);
    final material = context.isMaterialLook;
    Widget list = CustomScrollView(
      controller: controller,
      physics: onRefresh == null ? null : const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (inSheet)
          MornyePageSheetHeader(title: title, actions: actions, closes: closes)
        else if (material && header == null)
          AppSliverHeader.page(
            title: title,
            actions: actions,
            leading: closes
                ? AppIconButton(
                    tooltip: tr('Close'),
                    icon: const LookIcon(CupertinoIcons.xmark),
                    onPressed: () => Navigator.of(context).maybePop(),
                  )
                : null,
          )
        else
          SliverToBoxAdapter(
            child: header ?? _LargeTitle(title: title, top: inset.top),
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
      backgroundColor: inSheet || material
          ? theme.scaffoldBackgroundColor
          : Colors.transparent,
      body: inSheet || (material && header == null)
          ? list
          : Stack(
              children: [
                list,
                if (Navigator.of(context).canPop())
                  PositionedDirectional(
                    top: inset.top + 8,
                    start: homeInset,
                    child: HomeRoundButton(
                      closes ? CupertinoIcons.xmark : CupertinoIcons.back,
                      label: closes ? tr('Close') : tr('Back'),
                      onTap: () => Navigator.of(context).maybePop(),
                      blurBackdrop: true,
                    ),
                  ),
                if (actions.isNotEmpty)
                  PositionedDirectional(
                    top: inset.top + 8,
                    end: homeInset,
                    child: Row(spacing: 8, children: actions),
                  ),
              ],
            ),
    );
    return Theme(
      data: theme,
      child: inSheet || material ? page : NocBackdrop(child: page),
    );
  }
}

/// The rows of a page as slivers of the place that shows them, which has the
/// header and the way back.
class _PartSlivers extends StatelessWidget {
  const _PartSlivers({
    required this.part,
    required this.children,
    required this.slivers,
  });

  final SettingsPartScope part;
  final List<Widget> children;
  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) {
    // What a search found is in the groups; anything else stays out.
    final rows = part.only == null
        ? children
        : [
            for (final child in children)
              if (child is! Padding &&
                  child is! SizedBox &&
                  child is! SettingsSearchTarget)
                child,
          ];
    Widget group(int? built) {
      final shown = <Widget>[];
      var groups = 0;
      for (final row in rows) {
        // A title comes with the group under it.
        if (row is! SettingsSectionHeader && groups++ == built) break;
        shown.add(SliverToBoxAdapter(child: row));
      }
      return SliverMainAxisGroup(
        slivers: [...shown, if (built == null && part.only == null) ...slivers],
      );
    }

    return switch (part.groups) {
      null => group(null),
      final groups => ValueListenableBuilder(
        valueListenable: groups,
        builder: (_, built, _) => group(built),
      ),
    };
  }
}

ThemeData _settingsTheme(
  BuildContext context, {
  required double clarity,
  required bool inSheet,
}) {
  final app = Theme.of(context);
  final base = mornyeGlassTheme(app, glassClarity: clarity);
  if (app.extension<MaterialLook>() != null) return base;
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
      padding: EdgeInsetsDirectional.fromSTEB(
        homeInset,
        top + (canPop ? 64 : 16),
        72,
        12,
      ),
      child: Semantics(
        header: true,
        child: Text(title, style: Theme.of(context).textTheme.headlineMedium),
      ),
    );
  }
}

/// The ground and the messages of a page of the Material look that has its own
/// header.
class SettingsPageGround extends StatelessWidget {
  const SettingsPageGround({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).colorScheme.surface,
    body: child,
  );
}

/// Opens a page of Settings over the one [context] is on.
Future<void> openSettingsPage(BuildContext context, Widget page) =>
    Navigator.of(
      context,
    ).push(SteadyPageRoute<void>(builder: (_) => RestingTheme(child: page)));

/// Shows [message] at the foot of the page.
void showSettingsMessage(
  BuildContext context,
  String message, {
  SnackBarAction? action,
}) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(
    // A button would otherwise keep it there for good.
    SnackBar(content: Text(message), action: action, persist: false),
  );
