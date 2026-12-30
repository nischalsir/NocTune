// From Mornye (lib/screens/settings/settings_tab.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune: only the
// listener's row, which opens NocTune's profile.

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tr.dart';
import '../../third_party/mornye/material/look_icon.dart';
import '../../third_party/mornye/profile/profile_overview.dart';
import '../../third_party/mornye/profile/profile_page.dart';
import '../../third_party/mornye/profile/profile_words.dart';
import '../../third_party/mornye/settings_rows.dart';
import '../settings/settings_page_frame.dart';
import 'profile_avatar.dart';
import 'profile_overview_provider.dart';
import 'user_profile.dart';

/// The traits the profile row showed last, kept for the next visit.
List<ProfileTraitFact> _lastTraits = const [];

/// The listener's traits for the profile row. Reading them totals the
/// whole listening record, so it waits until [settled].
List<ProfileTraitFact> _traits(WidgetRef ref, {required bool settled}) {
  if (!settled) return _lastTraits;
  final traits = ref.watch(profileTraitsProvider).value;
  if (traits != null) _lastTraits = traits;
  return traits ?? _lastTraits;
}

/// The listener's picture, name and kind at the top of Settings. A tap opens
/// the profile.
class ProfileCard extends StatelessWidget {
  const ProfileCard({super.key});

  @override
  Widget build(BuildContext context) => _RouteSettled(
    builder: (context, settled) => Consumer(
      builder: (context, ref, _) {
        final theme = Theme.of(context);
        final profile = ref.watch(userProfileProvider);
        final named = profile.name.isNotEmpty;
        final traits = profileTraitLine(_traits(ref, settled: settled));
        return SettingsGroup(
          margin: EdgeInsets.zero,
          children: [
            ListTile(
              contentPadding: const EdgeInsetsDirectional.fromSTEB(20, 16, 16, 16),
              leading: ProfileAvatar(
                name: profile.name,
                photoPath: profile.photoPath,
                size: 56,
              ),
              title: Text(
                named ? profile.name : tr('Set up your profile'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge,
              ),
              subtitle: traits != null
                  ? Text(traits, maxLines: 1, overflow: TextOverflow.ellipsis)
                  : named || profile.photoPath != null
                  ? null
                  : Text(tr('Edit name and photo')),
              trailing: LookIcon(
                CupertinoIcons.forward,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              onTap: () => openSettingsPage(context, const ProfilePage()),
            ),
          ],
        );
      },
    ),
  );
}

/// Builds with `settled` false until the route around it has come in, so
/// heavy reads stay out of the page's transition.
class _RouteSettled extends StatefulWidget {
  const _RouteSettled({required this.builder});

  final Widget Function(BuildContext context, bool settled) builder;

  @override
  State<_RouteSettled> createState() => _RouteSettledState();
}

class _RouteSettledState extends State<_RouteSettled> {
  ModalRoute<Object?>? _route;
  bool _bound = false;
  bool _settled = false;

  /// Shown and done with its transition. A pushed route is first laid out
  /// offstage, where its animation reads as complete.
  bool get _cameIn {
    final route = _route;
    final animation = route?.animation;
    return route == null ||
        animation == null ||
        !route.offstage && animation.isCompleted;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_settled) return;
    final route = ModalRoute.of(context);
    if (_bound && identical(route, _route)) return;
    _bound = true;
    _route?.animation?.removeStatusListener(_changed);
    _route = route;
    if (_cameIn) {
      _settled = true;
      return;
    }
    route!.animation!.addStatusListener(_changed);
    // Coming on stage tells no one when the animation is already complete.
    if (route.offstage) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _changed(null));
    }
  }

  void _changed(AnimationStatus? _) {
    if (_settled || !mounted || !_cameIn) return;
    _route?.animation?.removeStatusListener(_changed);
    setState(() => _settled = true);
  }

  @override
  void dispose() {
    _route?.animation?.removeStatusListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _settled);
}
