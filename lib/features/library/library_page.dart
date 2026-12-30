import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/mornye_text_theme.dart';
import '../../core/theme/noc_palette.dart';
import '../../core/tr.dart';
import '../../core/widgets/empty_state.dart';
import '../../core/widgets/noc_backdrop.dart';
import '../../third_party/mornye/fast_scroller.dart';
import '../../third_party/mornye/library_rows.dart';
import '../../third_party/mornye/motion.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../home/home_shelves.dart';

/// The frame every page of the library shares: a way back and the page's
/// actions in glass at the top, which stay while the page scrolls under
/// them; the title, large at first and small between them once it has
/// scrolled away; and, on pages that can be searched, a field under it.
class LibraryPage extends StatefulWidget {
  const LibraryPage({
    super.key,
    required this.title,
    required this.slivers,
    this.actions = const [],
    this.searchHint,
    this.searchButton = true,
    this.onSearch,
    this.largeTitle = true,
    this.titleAt = 40,
    this.labelAt,
    this.artwork,
  });

  final String title;

  /// The page under its title.
  final List<Widget> Function(BuildContext context) slivers;
  final List<MornyeCapsuleAction> actions;

  /// Adds a search button, and says in its field what can be found.
  final String? searchHint;

  /// Leaves the search button out, for a page whose menu opens the search
  /// with [LibraryPageState.search].
  final bool searchButton;

  /// Told what is being searched for, trimmed, and empty once the search is
  /// over.
  final ValueChanged<String>? onSearch;

  /// Pages that show their name with a cover leave the large one out.
  final bool largeTitle;

  /// How far the page scrolls before its small title shows.
  final double titleAt;

  /// Names what is at a fraction of a long list, for its scroll thumb.
  final String? Function(double fraction)? labelAt;

  /// A header whose picture fills the top of the page, under the bar, which
  /// is clear until the small title shows. It is away during a search.
  final Widget? artwork;

  /// The bar under the status bar: its buttons with 8 around them.
  static const barHeight = 60.0;

  @override
  State<LibraryPage> createState() => LibraryPageState();
}

class LibraryPageState extends State<LibraryPage> {
  static const _barHeight = LibraryPage.barHeight;

  /// How much of the bar's foot fades out over the page. A heading that
  /// stays on screen starts above it, so nothing shows between the two.
  static const _barFade = 8.0;

  final _scroll = ScrollController();
  final _titleShown = ValueNotifier(false);
  final _field = TextEditingController();
  final _focus = FocusNode();
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(
      () => _titleShown.value = _scroll.offset > widget.titleAt,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    _titleShown.dispose();
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Opens the search, or closes it.
  void search() {
    if (_searching) return _closeSearch();
    setState(() => _searching = true);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _focus.requestFocus();
  }

  void _closeSearch() {
    _field.clear();
    setState(() => _searching = false);
    widget.onSearch?.call('');
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_searching,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _closeSearch();
    },
    child: NocBackdrop(
      child: MornyeType(
        child: Material(
          type: MaterialType.transparency,
          child: Builder(builder: _page),
        ),
      ),
    ),
  );

  Widget _page(BuildContext context) {
    final inset = MediaQuery.paddingOf(context);
    final theme = Theme.of(context);
    final background = context.noc.background;
    final artwork = _searching ? null : widget.artwork;
    final fade = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : MornyeMotion.effects.duration;
    final actions = [
      if (widget.searchHint != null && (widget.searchButton || _searching))
        (
          icon: _searching ? CupertinoIcons.xmark : CupertinoIcons.search,
          label: _searching ? tr('Close search') : tr('Search'),
          onPressed: (_) => search(),
        ),
      ...widget.actions,
    ];
    Widget list = CustomScrollView(
      controller: _scroll,
      slivers: [
        if (artwork != null)
          SliverToBoxAdapter(child: artwork)
        else
          // Holds the place of the bar drawn over the list, so headings that
          // stay on screen stop under it.
          SliverPersistentHeader(
            pinned: true,
            delegate: _BarSpace(inset.top + _barHeight - _barFade),
          ),
        if (widget.largeTitle)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(homeInset, 12, homeInset, 12),
              child: Semantics(
                header: true,
                child: Text(
                  widget.title,
                  style: theme.textTheme.headlineMedium,
                ),
              ),
            ),
          ),
        if (_searching)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(homeInset, 0, homeInset, 12),
              child: SettingsSearchField(
                controller: _field,
                focusNode: _focus,
                hint: widget.searchHint!,
                onChanged: (value) => widget.onSearch?.call(value.trim()),
              ),
            ),
          ),
        ...widget.slivers(context),
        // Clear of the navigation bar and mini-player over the page.
        SliverToBoxAdapter(child: SizedBox(height: inset.bottom + 24)),
      ],
    );
    if (widget.labelAt case final labelAt?) {
      list = MornyeFastScroller(
        controller: _scroll,
        labelAt: labelAt,
        child: list,
      );
    }
    return Stack(
      children: [
        list,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: inset.top + _barHeight,
          child: IgnorePointer(
            child: ValueListenableBuilder(
              valueListenable: _titleShown,
              builder: (context, shown, bar) => AnimatedOpacity(
                opacity: artwork == null || shown ? 1 : 0,
                duration: fade,
                child: bar,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [background, background, background.withAlpha(0)],
                    stops: [0, 1 - _barFade / (inset.top + _barHeight), 1],
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: inset.top + 8,
          left: homeInset,
          right: homeInset,
          height: 44,
          child: NavigationToolbar(
            middleSpacing: 12,
            leading: HomeRoundButton(
              CupertinoIcons.back,
              label: tr('Back'),
              onTap: () => Navigator.of(context).maybePop(),
              blurBackdrop: true,
            ),
            middle: ValueListenableBuilder(
              valueListenable: _titleShown,
              builder: (context, shown, title) => ExcludeSemantics(
                child: AnimatedOpacity(
                  opacity: shown ? 1 : 0,
                  duration: fade,
                  child: title,
                ),
              ),
              child: Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            trailing: actions.isEmpty
                ? null
                : MornyeActionCapsule(actions: actions),
          ),
        ),
      ],
    );
  }
}

class _BarSpace extends SliverPersistentHeaderDelegate {
  const _BarSpace(this.height);

  final double height;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      const SizedBox.expand();

  @override
  bool shouldRebuild(_BarSpace oldDelegate) => height != oldDelegate.height;
}

/// A heading that stays under the page's bar while the rows it names pass
/// below it.
class LibraryHeading extends StatelessWidget {
  const LibraryHeading(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      color: context.noc.background,
      padding: const EdgeInsets.fromLTRB(homeInset, 12, homeInset, 6),
      child: Semantics(
        header: true,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.primary,
          ),
        ),
      ),
    );
  }
}

/// The rest of the page while [value] loads, or why it could not be read,
/// or what [data] makes of it.
List<Widget> librarySlivers<T>(
  AsyncValue<T> value,
  List<Widget> Function(T value) data,
) => value.when(
  data: data,
  loading: () => const [
    SliverFillRemaining(
      hasScrollBody: false,
      child: Center(child: CircularProgressIndicator()),
    ),
  ],
  error: (_, _) => [
    LibraryEmpty(
      icon: CupertinoIcons.exclamationmark_circle,
      title: tr("Couldn't load your library"),
      message: tr(
        'Something went wrong while reading it. Close the app and open '
        'it again.',
      ),
    ),
  ],
);

/// Says that there is nothing to list, in the middle of what is left of the
/// page.
class LibraryEmpty extends StatelessWidget {
  const LibraryEmpty({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => SliverFillRemaining(
    hasScrollBody: false,
    child: EmptyState(
      icon: icon,
      title: title,
      message: message,
      action: action,
    ),
  );
}
