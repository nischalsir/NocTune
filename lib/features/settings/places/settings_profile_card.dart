// From Mornye (lib/screens/settings/places/settings_profile_card.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See LICENSE and COPYING in lib/third_party/mornye. Changed for NocTune:
// its own names and imports.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tr.dart';
import '../../../third_party/mornye/material/expressive_pressable.dart';
import '../../../third_party/mornye/material/material_layer.dart';
import '../../../third_party/mornye/profile/profile_overview.dart';
import '../../../third_party/mornye/profile/profile_words.dart';
import '../../../third_party/mornye/settings_rows.dart' show settingsGroupColor;
import '../../profile/profile_avatar.dart';
import '../../profile/profile_overview_provider.dart';
import '../../profile/user_profile.dart';

/// The listener's photo and name, which open the profile: a phone has them
/// over the places of Settings, a page with more room in its corner.
class SettingsProfileCard extends ConsumerStatefulWidget {
  const SettingsProfileCard({
    super.key,
    required this.photo,
    required this.hidden,
    required this.onPressed,
    this.small = false,
  });

  /// The photo, out of which the profile grows.
  final GlobalKey photo;

  /// Whether the open profile has the photo.
  final bool hidden;

  final VoidCallback onPressed;

  /// The form for the corner of the page, [cornerWidth] at most.
  final bool small;

  static const double cornerWidth = 236;
  static const double _cornerHeight = 56;

  @override
  ConsumerState<SettingsProfileCard> createState() =>
      _SettingsProfileCardState();
}

/// The last known kind of listener, so Settings opens with it.
List<ProfileTraitFact> _lastTraits = const [];

class _SettingsProfileCardState extends ConsumerState<SettingsProfileCard> {
  /// The whole listening history is read only once the page stands still.
  bool _settled = false;
  late final _settling = Timer(
    const Duration(milliseconds: 1100),
    () => setState(() => _settled = true),
  );

  @override
  void initState() {
    super.initState();
    _settling;
  }

  @override
  void dispose() {
    _settling.cancel();
    super.dispose();
  }

  List<ProfileTraitFact> get _traits {
    if (!_settled) return _lastTraits;
    final traits = ref.watch(profileTraitsProvider).value;
    return _lastTraits = traits ?? _lastTraits;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final small = widget.small;
    final profile = ref.watch(userProfileProvider);
    final String known = profile.name;
    final named = known.trim().isNotEmpty;
    final name = named ? known.trim() : tr('Set up your profile');
    final line =
        profileTraitLine(_traits, count: small ? 1 : 2) ??
        (named ? tr('Profile') : tr('Edit name and photo'));
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final size = small ? 44.0 : 60.0;
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          maxLines: small ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style:
              (small ? theme.textTheme.titleSmall : theme.textTheme.titleLarge)
                  ?.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
        ),
        AnimatedSwitcher(
          duration: motion.duration,
          switchInCurve: motion.curve,
          layoutBuilder: (child, others) => Stack(
            alignment: AlignmentDirectional.centerStart,
            children: [...others, ?child],
          ),
          child: Text(
            line,
            key: ValueKey(line),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style:
                (small ? theme.textTheme.bodySmall : theme.textTheme.bodyMedium)
                    ?.copyWith(color: colors.onSurfaceVariant),
          ),
        ),
      ],
    );
    final card = Tooltip(
      message: tr('Profile'),
      child: Semantics(
        button: true,
        label: '$name, $line',
        excludeSemantics: true,
        onTap: widget.onPressed,
        child: ExpressivePressable(
          color: settingsGroupColor(context),
          shape: const StadiumBorder(),
          tapBounce: false,
          onTap: widget.onPressed,
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              small ? 6 : 12,
              small ? 6 : 12,
              small ? 18 : 20,
              small ? 6 : 12,
            ),
            child: Row(
              mainAxisSize: small ? MainAxisSize.min : MainAxisSize.max,
              children: [
                Opacity(
                  key: widget.photo,
                  opacity: widget.hidden ? 0 : 1,
                  child: ProfileAvatar(
                    name: known,
                    photoPath: profile.photoPath,
                    shape: profile.shape,
                    size: size,
                  ),
                ),
                SizedBox(width: small ? 10 : 16),
                if (small)
                  Flexible(child: words)
                else ...[
                  Expanded(child: words),
                  const SizedBox(width: 8),
                  AppIcon(
                    Icons.chevron_right,
                    size: 24,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return small
        ? ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: SettingsProfileCard.cornerWidth,
              maxHeight: SettingsProfileCard._cornerHeight,
            ),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.2,
              child: card,
            ),
          )
        : card;
  }
}
