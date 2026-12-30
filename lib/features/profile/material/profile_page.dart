// From Mornye (lib/screens/settings/profile/profile_page.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in lib/third_party/mornye. Changed for NocTune:
// its own names and imports.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tr.dart';
import '../../../third_party/mornye/onboarding/onboarding_shapes.dart';
import '../../../third_party/mornye/material/app_icon_button.dart';
import '../../../third_party/mornye/material/bar_back_button.dart';
import '../../../third_party/mornye/material/grown_page_route.dart';
import '../../../third_party/mornye/material/material_layer.dart';
import '../../../third_party/mornye/material/material_motion_route.dart';
import 'profile_edit_stage.dart';
import 'profile_figures.dart';
import 'profile_head.dart';
import 'profile_motion.dart';
import 'profile_parts.dart';
import 'profile_photo.dart';
import 'profile_plan.dart';
import 'profile_route.dart';
import 'profile_stage.dart';
import 'profile_words.dart';
import '../../../third_party/mornye/material/transition_tap_guard.dart';
import '../../../third_party/mornye/profile/profile_overview.dart';
import '../../../third_party/mornye/profile/profile_share_screen.dart';
import '../../../third_party/mornye/material/expressive_button.dart';
import '../../../third_party/mornye/material/status_icons.dart';
import '../../settings/settings_actions.dart';
import '../../settings/settings_controller.dart';
import '../../settings/settings_page_frame.dart';
import '../profile_avatar.dart';
import '../profile_overview_provider.dart';
import '../user_profile.dart';

/// The listener's profile in the refreshed Material look: their photo in one
/// ring that says who they are, and little else around it. It is edited
/// where it stands.
class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key, required this.profile, this.route});

  /// As it was when the page opened, for the photo's first shape.
  final UserProfile profile;

  /// The route that opens it, whose photo comes from the page below.
  final ProfileRoute? route;

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage>
    with SingleTickerProviderStateMixin {
  late final _motion = ProfileMotion(
    this,
    shape: _shapeOf(widget.profile.shape),
  );
  // A turned tablet scrolls another view, from its own start.
  late final _scroll = ScrollController(
    initialScrollOffset: _scrolled.value,
    onAttach: (_) =>
        WidgetsBinding.instance.addPostFrameCallback((_) => _onScroll()),
  );
  // Keep the inner scrollable and the focused editor when the window
  // crosses the height where the editor needs its own viewport.
  final _content = GlobalKey();
  late final _scrolled = ValueNotifier(widget.route?.resume?.scroll ?? 0.0);
  late ProfilePlan _plan;
  final _name = TextEditingController();
  final _nameFocus = FocusNode();

  bool _editing = false;
  bool _busy = false;
  Uint8List? _photo;
  bool _removePhoto = false;
  SoftShape _shape = SoftShape.circle;

  Animation<double> get _opening =>
      widget.route?.opening ?? kAlwaysCompleteAnimation;

  static const _barFade = OpeningRamp(.5, .9);
  late final _barVisible = ValueNotifier(
    _barFade.transform(_opening.value) > 0,
  );

  static SoftShape _shapeOf(String? name) =>
      SoftShape.values.asNameMap()[name] ?? SoftShape.circle;

  /// The profile as it is stored.
  UserProfile get _stored => ref.read(userProfileProvider);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _opening
      ..addListener(_followOpening)
      ..addStatusListener(_onOpeningStatus);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _followOpening();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion.sync(context);
  }

  @override
  void dispose() {
    _opening
      ..removeListener(_followOpening)
      ..removeStatusListener(_onOpeningStatus);
    _scroll.dispose();
    _scrolled.dispose();
    _barVisible.dispose();
    _name.dispose();
    _nameFocus.dispose();
    _motion.dispose();
    super.dispose();
  }

  /// The ring comes out once the photo is well on its way.
  void _followOpening() {
    _barVisible.value = _barFade.transform(_opening.value) > 0;
    if (_opening.value < .34 ||
        _opening.status == AnimationStatus.reverse ||
        _editing ||
        _motion.ring.open.target == 1) {
      return;
    }
    _motion.ring.openTo(1, stiffness: 60);
    _motion.wake();
  }

  void _onOpeningStatus(AnimationStatus status) {
    if (status != AnimationStatus.reverse) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _motion.ring.openTo(0, stiffness: 150);
    _motion.wake();
  }

  void _onScroll() {
    if (!mounted || _scroll.positions.length != 1) return;
    final offset = _scroll.offset;
    widget.route?.scrollOffset = offset;
    _motion.dockRing(_plan.docked(offset));
    _scrolled.value = offset;
  }

  bool get _changed =>
      _name.text.trim() != _stored.name.trim() ||
      _photo != null ||
      _removePhoto && _stored.photoPath != null ||
      _shape != _shapeOf(_stored.shape);

  void _edit({bool name = false}) {
    if (_editing || _busy) return;
    final stored = _stored;
    _name.text = stored.name;
    setState(() {
      _editing = true;
      _photo = null;
      _removePhoto = false;
      _shape = _shapeOf(stored.shape);
    });
    if (_scroll.positions.length == 1 && _scroll.offset != 0) {
      final motion = ProfileMotion.shift(context);
      motion.duration == Duration.zero
          ? _scroll.jumpTo(0)
          : unawaited(
              _scroll.animateTo(
                0,
                duration: motion.duration,
                curve: motion.curve,
              ),
            );
    }
    _motion
      ..held = false
      ..edit(true)
      ..ring.openTo(0, stiffness: 190)
      ..look((ring) => ring.select(-1));
    // A finger that came for the shapes needs no keyboard over the page.
    if (name || isDesktopPlatform) _nameFocus.requestFocus();
  }

  void _leaveEditing() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _editing = false;
      _photo = null;
      _removePhoto = false;
    });
    _motion
      ..shape.to(_shapeOf(_stored.shape))
      ..edit(false)
      ..ring.openTo(1, stiffness: 90)
      ..wake();
  }

  Future<void> _backWhileEditing() async {
    if (!_editing || _busy) return;
    if (_changed &&
        !await confirmSetting(
          context,
          title: tr('Discard Changes?'),
          message: [
            tr('You have unsaved changes. Do you want to discard them?'),
          ],
          confirm: tr('Discard'),
        ))
      return;
    if (mounted) _cancel();
  }

  // Two releases can land before the bar has rebuilt in its new mode.
  void _cancel() {
    if (_editing && !_busy) _leaveEditing();
  }

  Future<void> _pickPhoto() async {
    if (!_editing || _busy) return;
    setState(() => _busy = true);
    try {
      final photo = await pickProfilePhoto();
      if (photo == null || !mounted) return;
      setState(() {
        _photo = photo;
        _removePhoto = false;
      });
    } catch (_) {
      if (!mounted) return;
      showSettingsMessage(
        context,
        tr('Choose a valid image smaller than 20 MB.'),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (!_editing || _busy) return;
    if (!_changed) return _leaveEditing();
    setState(() => _busy = true);
    try {
      await ref
          .read(userProfileProvider.notifier)
          .save(
            name: _name.text,
            photo: _photo,
            removePhoto: _removePhoto,
            // Nobody chose a shape by looking at them.
            shape: _shape == _shapeOf(_stored.shape) ? null : _shape.name,
          );
      if (mounted) _leaveEditing();
    } catch (_) {
      if (!mounted) return;
      showSettingsMessage(
        context,
        tr('Could not save your profile. Please try again.'),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    ref.listen(userProfileProvider.select((state) => state.shape), (_, shape) {
      if (_editing) return;
      _motion
        ..shape.to(_shapeOf(shape))
        ..wake();
    });
    final profile = ref.watch(userProfileProvider);
    final records = ref.watch(
      settingsProvider.select((s) => s.recordListening),
    );
    final reads = records ? ref.watch(profileOverviewProvider) : null;
    final data = reads?.value;
    final heard = data != null && !data.allTime.isEmpty;
    final rhythm = heard ? ref.watch(profileRhythmProvider) : null;
    // The hours come first in the ring, so it waits for them.
    final told = heard && !(rhythm!.isLoading && !rhythm.hasValue);
    final figures = told
        ? ProfileFigures.of(data, rhythm.value)
        : ProfileFigures.empty;
    _show(figures, ProfileGoalFact.of(heard ? data : null));
    final words = told
        ? ProfileWords(
            context,
            overview: data,
            rhythm: rhythm.value,
            figures: figures,
            now: DateTime.now(),
          )
        : null;
    final ProfileLine? line;
    if (!records) {
      line = ProfileLine(
        Icons.insights_outlined,
        tr('Recording is off'),
        tr('Turn it on and what you play from now on shows up here.'),
      );
    } else if (data == null) {
      line = reads!.hasError
          ? ProfileLine(
              Icons.error_outline,
              tr('Could not load listening statistics'),
              '',
            )
          : null;
    } else {
      line = heard
          ? null
          : ProfileLine(
              Icons.favorite_outline,
              tr('Nice to meet you'),
              tr('Your ring grows as you listen'),
            );
    }
    // Whether the ring has faces, which keep their room while they are read.
    final tells = heard || !records || line == null;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return PopScope(
      canPop: !_editing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_backWhileEditing());
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: statusIconsOver(scheme.surface),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          resizeToAvoidBottomInset: false,
          body: LayoutBuilder(
            builder: (context, constraints) {
              final padding = MediaQuery.paddingOf(context);
              final textScale = MediaQuery.textScalerOf(context)
                  .scale(1)
                  .clamp(.8, 1.3);
              ProfilePlan planned(int noteLines) => ProfilePlan(
                constraints.biggest,
                padding: padding,
                textScale: textScale,
                noteLines: noteLines,
                computer: isDesktopPlatform,
                rtl: rtl,
                tells: tells,
              );
              var plan = planned(1);
              final noteLines = ProfileWords.noteLines(
                context,
                words == null
                    ? [?line?.note]
                    : figures.faces.map((face) => words.headline(face).note),
                plan.width,
                textScale: textScale,
              );
              if (noteLines > 1) plan = planned(noteLines);
              final page = _page(
                context,
                plan,
                tells: tells,
                profile: profile,
                goals: records && (data != null || !reads!.hasError),
                known: data != null,
                overview: heard ? data : null,
                figures: figures,
                records: records,
                lineOf: (sight) => switch ((words, sight.face)) {
                  (final words?, final face?) =>
                    sight.slice < 0
                        ? words.headline(face)
                        : words.slice(face, sight.slice),
                  _ => line,
                },
                words: words,
              );
              // A shorter history or taller viewport may clamp pixels in
              // layout without notifying the scroll controller.
              return NotificationListener<ScrollMetricsNotification>(
                onNotification: (_) {
                  _onScroll();
                  return false;
                },
                child: page,
              );
            },
          ),
        ),
      ),
    );
  }

  /// Paint the slices and their labels from the same figures. A refresh
  /// can shorten the list of decades or drop the current face altogether.
  void _show(ProfileFigures figures, List<ProfileGoalFact> facts) {
    final fill = _motion.updateFacts(facts);
    if (figures != _motion.ring.figures) {
      _motion.look((ring) => ring.figures = figures);
    } else if (fill) {
      _motion.wake();
    }
  }

  void _share() {
    // A pointer held across the exit fade still belongs to the old button.
    if (_editing || !ref.read(settingsProvider).recordListening) return;
    final overview = ref.read(profileOverviewProvider).value;
    if (overview == null || overview.allTime.isEmpty) return;
    unawaited(
      openProfileShare(
        context,
        profile: _stored,
        overview: overview,
        rhythm: ref.read(profileRhythmProvider).value,
      ),
    );
  }

  Widget _page(
    BuildContext context,
    ProfilePlan plan, {
    required bool tells,
    required bool goals,
    required bool known,
    required UserProfile profile,
    required ProfileOverview? overview,
    required ProfileFigures figures,
    required bool records,
    required ProfileLine? Function(RingSight sight) lineOf,
    required ProfileWords? words,
  }) {
    _plan = plan;
    _motion.dockRing(plan.docked(_scrolled.value));
    final asks = profile.name.trim().isEmpty;
    final name = asks ? tr('Set up your profile') : profile.name.trim();
    final beside = plan.beside;
    final stage = MediaQuery.withClampedTextScaling(
      minScaleFactor: .8,
      maxScaleFactor: 1.3,
      child: ProfileStage(
        plan: plan,
        motion: _motion,
        editing: _editing,
        scrolled: _scrolled,
        opening: _opening,
        figures: figures,
        lineOf: lineOf,
        name: name,
        onAddName: asks ? () => _edit(name: true) : null,
        action: !records
            ? ExpressiveButton(
                tonal: true,
                icon: const AppIcon(Icons.fiber_manual_record),
                child: Text(tr('Turn on recording')),
                onPressed: _editing
                    ? null
                    : () {
                        if (_editing) return;
                        ref
                            .read(settingsProvider.notifier)
                            .setRecordListening(true);
                      },
              )
            : null,
      ),
    );
    final parts = ProfileParts(
      motion: _motion,
      opening: _opening,
      scrolled: _scrolled,
      overview: overview,
      goals: goals,
      known: known,
      beside: beside,
    );
    final hasPhoto =
        _photo != null || !_removePhoto && profile.photoPath != null;
    final keyboard = _editing ? MediaQuery.viewInsetsOf(context).bottom : 0.0;
    final inset = math.max(keyboard, MediaQuery.paddingOf(context).bottom);
    final bottom = ProfileEditStage.bottomOf(plan) + 12;
    // In a short window the photo actions may wrap. Let the form set
    // the scroll extent so all eight shapes remain reachable as well.
    final short =
        bottom + 52 + MediaQuery.viewPaddingOf(context).bottom >
        plan.size.height;
    final lift = keyboard == 0 || short
        ? 0.0
        : math.max(
            0.0,
            bottom + (hasPhoto ? 52 : 0) + inset - plan.size.height,
          );
    final shares = overview != null;
    // Take the whole pane out of keyboard traversal as soon as editing
    // starts. Its parts fade separately, on the same clock.
    Widget browsing(Widget child) => ExcludeFocus(
      excluding: _editing,
      child: TransitionTapGuard(ignoring: _editing, child: child),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          child: FadeTransition(
            opacity: _opening.drive(
              const OpeningRamp(0, ProfileRoute.coveredAt),
            ),
            child: ColoredBox(color: Theme.of(context).colorScheme.surface),
          ),
        ),
        _EditRoom(
          short: short,
          editing: _editing,
          height: plan.size.height,
          inset: inset,
          lift: lift,
          child: Stack(
            key: _content,
            fit: StackFit.passthrough,
            clipBehavior: Clip.none,
            children: [
              if (beside) ...[
                Positioned.fill(child: browsing(stage)),
                PositionedDirectional(
                  start: plan.partsLeft - 12,
                  end: 0,
                  top: 0,
                  bottom: 0,
                  child: browsing(
                    _PartsBeside(
                      scroll: _scroll,
                      scrolled: _scrolled,
                      plan: plan,
                      editing: _editing,
                      parts: parts,
                    ),
                  ),
                ),
              ] else
                Positioned.fill(
                  child: browsing(_upright(plan, stage, parts, tells: tells)),
                ),
              Positioned.fill(
                child: ProfileHead(
                  plan: plan,
                  motion: _motion,
                  scrolled: _scrolled,
                  opening: _opening,
                  source: () => widget.route?.source,
                  sourceOpacity: widget.route?.sourceOpacity,
                  sourceFillsCircle:
                      widget.route?.from != null &&
                      profileShape(context, profile.shape) == null,
                  name: name,
                  asks: asks,
                  ringName: (face, slice) => words?.ringName(face, slice) ?? '',
                  nameEnd: shares ? 116 : 68,
                  photo: _photoOf(profile, plan.photo * 2),
                ),
              ),
              MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: ProfileEditStage(
                  plan: plan,
                  motion: _motion,
                  shape: _shape,
                  lift: lift,
                  name: _name,
                  nameFocus: _nameFocus,
                  busy: _busy,
                  hasPhoto: hasPhoto,
                  onShape: (shape) {
                    if (!_editing || _busy) return;
                    setState(() => _shape = shape);
                    _motion
                      ..shape.to(shape)
                      ..wake();
                  },
                  onPickPhoto: _pickPhoto,
                  onRemovePhoto: () {
                    if (!_editing || _busy) return;
                    setState(() {
                      _photo = null;
                      _removePhoto = true;
                    });
                  },
                  onDone: _save,
                ),
              ),
            ],
          ),
        ),
        if (short && _editing)
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: plan.bar + 8,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Theme.of(context).colorScheme.surface,
                    Theme.of(context).colorScheme.surface.withValues(alpha: 0),
                  ],
                  stops: [plan.bar / (plan.bar + 8), 1],
                ),
              ),
            ),
          ),
        Positioned(
          left: beside ? plan.middle.dx - plan.width / 2 - 8 : 0,
          width: beside ? plan.width + 16 : plan.size.width,
          top: plan.bar - kToolbarHeight / 2,
          height: kToolbarHeight,
          child: _toolbar(
            _Bar(
              editing: _editing,
              busy: _busy,
              onBack: _editing
                  ? (_busy ? null : _cancel)
                  : () {
                      if (!_editing) unawaited(Navigator.maybePop(context));
                    },
              onEdit: _editing ? _save : _edit,
              onShare: shares ? _share : null,
            ),
          ),
        ),
        if (widget.route case final route?
            when !_editing && defaultTargetPlatform != TargetPlatform.android)
          GrownPageEdgeBack(route: route),
      ],
    );
  }

  // On a tablet the card can sit directly over Edit. A second tap there
  // belongs to the opening, until the buttons can actually be seen.
  Widget _toolbar(Widget child) => ValueListenableBuilder(
    valueListenable: _barVisible,
    builder: (_, visible, bar) => ExcludeFocus(
      excluding: !visible,
      child: IgnorePointer(ignoring: !visible, child: bar),
    ),
    child: FadeTransition(opacity: _opening.drive(_barFade), child: child),
  );

  Widget _photoOf(UserProfile profile, double size) {
    final motion = ProfileMotion.fade(context);
    final path = _removePhoto ? null : profile.photoPath;
    final picked = _editing ? _photo : null;
    return AnimatedSwitcher(
      duration: motion.duration,
      child: ListenableBuilder(
        key: ValueKey(picked ?? path),
        listenable: _name,
        builder: (context, _) => ProfilePicture(
          name: _editing ? _name.text : profile.name,
          photo: picked,
          photoPath: path,
          shownAt: widget.route?.photoSize ?? settingsPhotoSize,
          size: size,
        ),
      ),
    );
  }

  Widget _upright(
    ProfilePlan plan,
    Widget stage,
    Widget parts, {
    required bool tells,
  }) {
    final sides = MediaQuery.paddingOf(context);
    return CustomScrollView(
      controller: _scroll,
      physics: _editing ? const NeverScrollableScrollPhysics() : null,
      slivers: [
        SliverToBoxAdapter(
          child: SizedBox(
            height: plan.end(tells: tells),
            child: stage,
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            plan.partsMargin + sides.left,
            36,
            plan.partsMargin + sides.right,
            24,
          ),
          sliver: parts,
        ),
        const _FootRoom(),
      ],
    );
  }
}

/// What the system bar at the bottom covers.
class _FootRoom extends StatelessWidget {
  const _FootRoom();

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: SizedBox(height: MediaQuery.viewPaddingOf(context).bottom),
  );
}

/// In a short window the editor opens at the name and photo actions.
/// Pull down for the shapes. Keep the same viewport when the keyboard opens.
class _EditRoom extends StatelessWidget {
  const _EditRoom({
    required this.short,
    required this.editing,
    required this.height,
    required this.inset,
    required this.lift,
    required this.child,
  });

  final bool short;
  final bool editing;
  final double height;
  final double inset;
  final double lift;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!short) {
      return Transform.translate(offset: Offset(0, -lift), child: child);
    }
    return SingleChildScrollView(
      reverse: true,
      primary: false,
      physics: editing
          ? const ClampingScrollPhysics()
          : const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.only(bottom: editing ? inset : 0),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: height),
        child: child,
      ),
    );
  }
}

/// The parts beside the ring, which scroll under the top of the page.
class _PartsBeside extends StatelessWidget {
  const _PartsBeside({
    required this.scroll,
    required this.scrolled,
    required this.plan,
    required this.editing,
    required this.parts,
  });

  final ScrollController scroll;
  final ValueNotifier<double> scrolled;
  final ProfilePlan plan;
  final bool editing;
  final Widget parts;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    return Stack(
      fit: StackFit.expand,
      children: [
        CustomScrollView(
          controller: scroll,
          physics: editing ? const NeverScrollableScrollPhysics() : null,
          slivers: [
            SliverPadding(
              padding: EdgeInsetsDirectional.fromSTEB(
                12,
                plan.partsTop,
                plan.partsMargin,
                24,
              ),
              sliver: parts,
            ),
            const _FootRoom(),
          ],
        ),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: plan.partsTop,
          child: IgnorePointer(
            child: ValueListenableBuilder(
              valueListenable: scrolled,
              builder: (context, scrolled, child) => Opacity(
                opacity: (scrolled / 24).clamp(0.0, 1.0),
                child: child,
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0, 1 - 22 / plan.partsTop, 1],
                    colors: [surface, surface, surface.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Back, Share and Edit, which editing turns into Cancel and Save.
class _Bar extends StatelessWidget {
  const _Bar({
    required this.editing,
    required this.busy,
    required this.onBack,
    required this.onEdit,
    required this.onShare,
  });

  final bool editing;
  final bool busy;
  final VoidCallback? onBack;
  final VoidCallback onEdit;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = barControlStyle(scheme);
    final motion = ProfileMotion.fade(context);
    return Row(
      children: [
        SizedBox(
          width: BarBackButton.slotWidth(context),
          child: Center(
            child: AppIconButton.filledTonal(
              key: ValueKey(editing),
              tooltip: editing
                  ? tr('Cancel')
                  : MaterialLocalizations.of(context).backButtonTooltip,
              isSelected: editing,
              icon: const AppIcon(Icons.arrow_back),
              selectedIcon: const AppIcon(Icons.close),
              style: style,
              onPressed: onBack,
            ),
          ),
        ),
        const Spacer(),
        IgnorePointer(
          ignoring: editing,
          child: ExcludeSemantics(
            excluding: editing,
            child: AnimatedOpacity(
              opacity: editing ? 0 : 1,
              duration: motion.duration,
              curve: motion.curve,
              child: ProfileArrival(
                child: onShare == null
                    ? null
                    : AppIconButton.filledTonal(
                        tooltip: tr('Share profile'),
                        icon: const AppIcon(Icons.ios_share),
                        style: style,
                        onPressed: editing ? null : onShare,
                      ),
              ),
            ),
          ),
        ),
        AppIconButton.filledTonal(
          // A held Save must not turn into a tap on Edit after Cancel.
          key: ValueKey(editing),
          tooltip: editing ? tr('Save') : tr('Edit profile'),
          isSelected: editing,
          icon: const AppIcon(Icons.edit_outlined),
          selectedIcon: const AppIcon(Icons.check),
          style: editing
              ? ButtonStyle(
                  backgroundColor: WidgetStatePropertyAll(
                    busy
                        ? scheme.primary.withValues(alpha: .4)
                        : scheme.primary,
                  ),
                  foregroundColor: WidgetStatePropertyAll(scheme.onPrimary),
                )
              : style,
          onPressed: busy ? null : onEdit,
        ),
        const SizedBox(width: 8),
      ],
    );
  }
}
