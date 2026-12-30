// From Mornye (lib/screens/repo/shelf/shelf_extension_sections.dart),
// https://github.com/zarzet/Mornye
// Copyright 2026 zarzet
// SPDX-License-Identifier: LGPL-3.0-only
// See lib/third_party/mornye/LICENSE. Changed for NocTune's own extensions.

part of 'shelf_extension_page.dart';

/// The icon, the name, and how the extension is.
class _Name extends ConsumerWidget {
  const _Name({required this.page, required this.item});

  final _ShelfExtensionPageState page;
  final ShelfItem item;

  String _line(BuildContext context, {required bool asking}) {
    if (item.busy)
      return tr('Getting version {version}', {'version': item.newest});
    if (item.broken) return tr('Could not start');
    if (item.silent) {
      return asking
          ? tr('Asking its service')
          : tr('Its service is not answering');
    }
    if (item.hasUpdate) {
      return tr('Version {version}, and {newest} is ready', {
        'version': item.version,
        'newest': item.newest,
      });
    }
    return tr('Version {version}', {'version': item.version});
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final phone = materialPhoneLayout(context);
    final asking = ref.watch(
      shelfAskingProvider.select((asked) => asked.contains(item.id)),
    );
    final icon = ShelfIconBox(item.id, size: _FlyingIcon.sizeOf(context));
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Row(
        children: [
          AnimatedBuilder(
            key: page._iconSlot,
            animation: page._opening,
            builder: (context, child) => Opacity(
              // On its way it is drawn over the page.
              opacity:
                  page._opening.isCompleted ||
                      page.widget.route?.iconRect == null
                  ? 1
                  : 0,
              child: child,
            ),
            child: icon,
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontSize: phone ? 28 : 32,
                      height: 1.12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.6,
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                ShelfLine(
                  _line(context, asking: asking),
                  maxLines: 2,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontSize: 15,
                    height: 1.3,
                    fontWeight: FontWeight.w500,
                    color: item.troubled && !item.busy
                        ? scheme.error
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// What there is to do: install it, or update it, switch it and remove it.
class _Actions extends ConsumerWidget {
  const _Actions({required this.page, required this.item});

  final _ShelfExtensionPageState page;
  final ShelfItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asking = ref.watch(
      shelfAskingProvider.select((asked) => asked.contains(item.id)),
    );
    final double Function(ShelfPicture)? fill = item.busy
        ? (picture) => picture.fillOf(item.key)
        : null;
    final motion = AppMotion.surface(context);
    final top = !item.installed
        ? ShelfButton(
            key: const ValueKey('install'),
            large: true,
            label: item.busy ? tr('Installing') : tr('Install'),
            fill: fill,
            onPressed: item.busy ? null : () => page._get(item),
          )
        : item.busy
        ? ShelfButton(
            key: const ValueKey('update'),
            large: true,
            label: tr('Updating'),
            fill: fill,
            onPressed: null,
          )
        : item.silent
        ? ShelfButton(
            key: const ValueKey('check'),
            large: true,
            label: asking ? tr('Asking its service') : tr('Check again'),
            onPressed: asking
                ? null
                : () => ref.read(shelfAskingProvider.notifier).ask(item.copy!),
          )
        : item.hasUpdate
        ? ShelfButton(
            key: const ValueKey('update'),
            large: true,
            label: tr('Update to {version}', {'version': item.newest}),
            onPressed: () => page._get(item),
          )
        : item.broken
        ? ShelfButton(
            key: const ValueKey('retry'),
            large: true,
            label: tr('Retry'),
            onPressed: page._retrying ? null : () => page._retry(item),
          )
        : null;
    final buttons = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        ?top,
        if (item.installed && item.copy != null)
          _Switch(page: page, item: item),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (item.broken)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: ShelfNotice(
                item.copy!.errorMessage ?? tr('Error loading extension'),
              ),
            ),
          // It cannot take a duration of zero.
          if (motion.duration == Duration.zero)
            buttons
          else
            AnimatedSize(
              duration: motion.duration,
              curve: motion.curve,
              alignment: Alignment.topCenter,
              clipBehavior: Clip.none,
              child: buttons,
            ),
        ],
      ),
    );
  }
}

/// Whether the extension is on, and the bin beside it.
class _Switch extends StatelessWidget {
  const _Switch({required this.page, required this.item});

  final _ShelfExtensionPageState page;
  final ShelfItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final on = item.enabled;
    final height = math.max(
      58.0,
      MediaQuery.textScalerOf(context).scale(17) * 1.4 + 20,
    );
    final toggle = item.broken ? null : () => page._switch(item, !on);
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 260), Curves.easeOutCubic),
    );
    return Row(
      spacing: 8,
      children: [
        Expanded(
          child: MergeSemantics(
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: on ? 1 : 0),
              duration: motion.duration,
              curve: motion.curve,
              builder: (context, lit, child) => ExpressivePressable(
                color: Color.lerp(
                  settingsGroupColor(context),
                  scheme.secondaryContainer,
                  lit,
                ),
                shape: const StadiumBorder(),
                pressedShape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(18)),
                ),
                onTap: toggle,
                child: child!,
              ),
              child: SizedBox(
                height: height,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 26, end: 14),
                  child: Row(
                    children: [
                      Expanded(
                        child: ExcludeSemantics(
                          child: ShelfLine(
                            on ? tr('On') : tr('Off'),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              color: on
                                  ? scheme.onSecondaryContainer
                                  : scheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                      MornyeSwitch(
                        value: on,
                        semanticLabel: item.name,
                        onChanged: toggle == null ? null : (_) => toggle(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox.square(
          dimension: height,
          child: AppIconButton.filledTonal(
            key: const ValueKey('remove'),
            icon: const Icon(Icons.delete_outline),
            tooltip: tr('Remove'),
            style: IconButton.styleFrom(
              backgroundColor: settingsGroupColor(context),
              foregroundColor: scheme.onSurface,
              fixedSize: Size.square(height),
            ),
            onPressed: item.busy ? null : () => unawaited(page._remove(item)),
          ),
        ),
      ],
    );
  }
}

class _About extends StatelessWidget {
  const _About({required this.item});

  final ShelfItem item;

  @override
  Widget build(BuildContext context) {
    final text = item.description;
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
      child: _Description(
        text: text,
        style: Theme.of(context).textTheme.bodyLarge
            ?.copyWith(fontSize: 17, height: 1.45, letterSpacing: 0),
      ),
    );
  }
}

/// An extension's description folded to a few lines, with a More button
/// when it runs longer. More, or a tap on the text, unfolds it; a tap on
/// the unfolded text folds it again.
class _Description extends StatefulWidget {
  const _Description({required this.text, this.style});

  final String text;
  final TextStyle? style;
  static const maxLines = 4;

  @override
  State<_Description> createState() => _DescriptionState();
}

class _DescriptionState extends State<_Description> {
  bool _open = false;

  void _toggle() => setState(() => _open = !_open);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style =
        widget.style ??
        theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurface,
        );
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: _Description.maxLines,
        )..layout(maxWidth: constraints.maxWidth);
        final folds = painter.didExceedMaxLines;
        painter.dispose();
        final text = Text(
          widget.text,
          style: style,
          maxLines: _open ? null : _Description.maxLines,
          overflow: _open ? null : TextOverflow.ellipsis,
        );
        if (!folds) return text;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: _toggle,
              child: text,
            ),
            if (!_open)
              TextButton(
                onPressed: _toggle,
                child: Text(
                  MaterialLocalizations.of(context).moreButtonTooltip,
                ),
              ),
          ],
        );
      },
    );
  }
}

/// A heading with what belongs under it.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [ShelfHeading(title), child],
    ),
  );
}

/// Takes the height of [child] on the surface spring when it changes.
class _Growing extends StatelessWidget {
  const _Growing({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.surface(context);
    // It cannot take a duration of zero.
    if (motion.duration == Duration.zero) return child;
    return AnimatedSize(
      duration: motion.duration,
      curve: motion.curve,
      alignment: Alignment.topCenter,
      child: child,
    );
  }
}

/// One line of a group: a picture, words, and what ends it.
class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.color,
    this.onTap,
    this.selected,
    this.tall = false,
    this.lines = 2,
  });

  final Widget leading;
  final String title;
  final String? subtitle;

  /// The most lines [subtitle] takes.
  final int lines;
  final Widget? trailing;

  /// The colour of the words when they say that something is wrong.
  final Color? color;
  final VoidCallback? onTap;
  final bool? selected;
  final bool tall;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final least = tall ? 68.0 : 58.0;
    final row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: least),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(18, 8, 14, 8),
        child: Row(
          children: [
            SizedBox(width: 26, child: Center(child: leading)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ShelfLine(
                    title,
                    maxLines: 3,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontSize: 16,
                      height: 1.3,
                      fontWeight: tall ? FontWeight.w600 : FontWeight.w500,
                      letterSpacing: 0,
                      color: color ?? scheme.onSurface,
                    ),
                  ),
                  if (subtitle case final subtitle?)
                    ShelfLine(
                      subtitle,
                      maxLines: lines,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 14,
                        height: 1.35,
                        color: color ?? scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            if (trailing case final trailing?) ...[
              const SizedBox(width: 10),
              ShelfSnug(child: trailing),
            ],
          ],
        ),
      ),
    );
    final onTap = this.onTap;
    if (onTap == null) return MergeSemantics(child: row);
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(onTap: onTap, child: row),
    );
  }
}

/// What the extension can do. Every line shows itself in the picture.
class _Brings extends ConsumerWidget {
  const _Brings({required this.page, required this.item});

  final _ShelfExtensionPageState page;
  final ShelfItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final abilities = item.abilities;
    if (abilities.isEmpty) return const SizedBox.shrink();
    final motion = ref.watch(shelfMotionProvider);
    final scheme = Theme.of(context).colorScheme;
    final downloads = item.extension.hasDownloadProvider;
    final many = abilities.length > 1;
    return _Section(
      title: tr('What it brings'),
      // The installed copy can bring more than its offer said.
      child: _Growing(
        child: ValueListenableBuilder(
          valueListenable: motion.shown,
          builder: (context, shown, _) => ShelfGroup(
            selected: many && motion.picture.only == item.key
                ? abilities.indexOf(shown ?? abilities.first)
                : null,
            children: [
              for (final ability in abilities)
                _Row(
                  leading: Icon(ability.icon, size: 22, color: scheme.primary),
                  title: ability.brought(downloads: downloads),
                  selected: many ? ability == shown : null,
                  onTap: many ? () => page._choose(item, ability) : null,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// How many of the downloads came from an extension, and the covers of the
/// last of them.
final _songsFromProvider = Provider.autoDispose
    .family<({int count, List<String> covers}), String>((ref, id) {
      final done = [
        for (final item in ref.watch(
          extensionControllerProvider.select((state) => state.downloadQueue),
        ))
          if (item.status == ExtensionDownloadStatus.completed &&
              item.track.providerId == id)
            item,
      ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return (
        count: done.length,
        covers: {
          for (final item in done)
            if (item.track.coverUrl.isNotEmpty) item.track.coverUrl,
        }.take(4).toList(),
      );
    });

class _Songs extends ConsumerWidget {
  const _Songs({required this.copy});

  final InstalledExtension copy;

  static const _cover = 44.0, _step = 25.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(_songsFromProvider(copy.id));
    return ShelfReveal(child: songs.count == 0 ? null : _row(context, songs));
  }

  Widget _row(BuildContext context, ({int count, List<String> covers}) songs) {
    final theme = Theme.of(context);
    final ground = settingsGroupColor(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: ShelfGroup(
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(18, 14, 16, 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    tr(
                      '{count, plural, =1{1 song came from here} other{{count} songs came from here}}',
                      {'count': songs.count},
                    ),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (songs.covers.isNotEmpty)
                  SizedBox(
                    width: _cover + _step * (songs.covers.length - 1) + 4,
                    height: _cover + 4,
                    child: Stack(
                      children: [
                        for (final (index, cover)
                            in songs.covers.indexed.toList().reversed)
                          PositionedDirectional(
                            start: index * _step,
                            top: 0,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: ground,
                                borderRadius: BorderRadius.circular(13),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(11),
                                  child: Image(
                                    image: coverImageProvider(
                                      cover,
                                      cacheWidth: 132,
                                    )!,
                                    width: _cover,
                                    height: _cover,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) =>
                                        const SizedBox.square(
                                          dimension: _cover,
                                        ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The options of the extension itself.
class _Options extends StatelessWidget {
  const _Options({required this.copy});

  final InstalledExtension copy;

  @override
  Widget build(BuildContext context) => _Section(
    title: tr('Settings'),
    child: SettingsGroup(
      margin: EdgeInsets.zero,
      children: [
        for (final field in copy.settings)
          ExtensionSettingItem(
            key: ValueKey(field.key),
            extensionId: copy.id,
            field: field,
          ),
      ],
    ),
  );
}

/// The addresses of an extension that uses many, in one row that opens.
class _Reach extends StatefulWidget {
  const _Reach({required this.addresses});

  final List<String> addresses;

  @override
  State<_Reach> createState() => _ReachState();
}

class _ReachState extends State<_Reach> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final motion = AppMotion.surface(context);
    final row = _Row(
      key: const ValueKey('addresses'),
      leading: Icon(Icons.language, size: 21, color: color),
      title: tr('{count, plural, other{May reach {count} addresses}}', {
        'count': widget.addresses.length,
      }),
      subtitle: widget.addresses.join(', '),
      lines: _open ? 999 : 1,
      trailing: Icon(
        _open ? Icons.expand_less : Icons.expand_more,
        size: 24,
        color: color,
      ),
      onTap: () => setState(() => _open = !_open),
    );
    return Semantics(
      expanded: _open,
      child: motion.duration == Duration.zero
          ? row
          : AnimatedSize(
              duration: motion.duration,
              curve: motion.curve,
              alignment: Alignment.topCenter,
              child: row,
            ),
    );
  }
}

/// Whether the service answers, and what the extension may use.
class _Connection extends ConsumerWidget {
  const _Connection({required this.item, required this.copy});

  final ShelfItem item;
  final InstalledExtension copy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final asking = ref.watch(
      shelfAskingProvider.select((asked) => asked.contains(item.id)),
    );
    final health = item.health;
    final status = health?.status ?? ServiceStatus.unknown;
    final answered = [
      for (final result in health?.results ?? const <HealthResult>[])
        if (result.latency > Duration.zero) result.latency.inMilliseconds,
    ];
    final checked = switch (health?.checkedAt) {
      null => null,
      final time => tr('Last checked at {fromDateTime}', {
        'fromDateTime': TimeOfDay.fromDateTime(time).format(context),
      }),
    };
    final title = item.off
        ? tr('Switched off')
        : asking
        ? tr('Asking its service')
        : switch (status) {
            ServiceStatus.offline => tr('Not answering'),
            ServiceStatus.unknown => tr('Not checked'),
            _ => status.label,
          };
    final wrong = !item.off && !asking && status == ServiceStatus.offline;
    void ask() => ref.read(shelfAskingProvider.notifier).ask(item.copy!);
    final addresses = [
      for (final permission in copy.permissions)
        if (_isAddress(permission)) permission.substring(8),
    ];
    return _Section(
      title: tr('Connection'),
      // Each check has a row, once the service was asked.
      child: _Growing(
        child: ShelfGroup(
          children: [
            if (copy.healthChecks.isNotEmpty)
              _Row(
                key: const ValueKey('connection'),
                tall: true,
                leading: asking && !item.off
                    ? AppLoadingIndicator(size: 24, color: scheme.primary)
                    : _Pulse(
                        color: item.off
                            ? scheme.outline
                            : wrong
                            ? scheme.error
                            : scheme.primary,
                        beats: !item.off && status == ServiceStatus.online,
                      ),
                title: title,
                color: wrong ? scheme.error : null,
                subtitle: item.off
                    ? null
                    : status == ServiceStatus.online && answered.isNotEmpty
                    ? tr('Answers in {milliseconds} ms', {
                        'milliseconds': answered.reduce(math.max),
                      })
                    : checked,
                trailing: item.off
                    ? null
                    : ShelfButton(
                        label: tr('Check'),
                        height: 38,
                        color: scheme.secondaryContainer,
                        ink: scheme.onSecondaryContainer,
                        onPressed: asking ? null : ask,
                      ),
              ),
            if (!item.off && health != null && health.results.length > 1)
              for (final result in health.results)
                _Row(
                  leading: LookIcon(
                    result.status.icon,
                    size: 21,
                    color: result.status == ServiceStatus.offline
                        ? scheme.error
                        : scheme.onSurfaceVariant,
                  ),
                  title: result.check.label,
                  subtitle: [
                    result.status.label,
                    if (result.latency > Duration.zero)
                      '${result.latency.inMilliseconds} ms',
                    if (result.message.isNotEmpty) result.message,
                  ].join(' · '),
                ),
            if (addresses.length > 3) _Reach(addresses: addresses),
            for (final permission in copy.permissions)
              if (addresses.length <= 3 || !_isAddress(permission))
                _permission(context, permission),
          ],
        ),
      ),
    );
  }

  static bool _isAddress(String permission) =>
      permission.startsWith('network:') &&
      permission != 'network:*' &&
      permission != 'network:http';

  Widget _permission(BuildContext context, String permission) {
    final (icon, words) = switch (permission) {
      'network:*' => (Icons.language, tr('May reach every address')),
      'network:http' => (
        Icons.warning_amber_outlined,
        tr('Unencrypted HTTP connections allowed'),
      ),
      _ when permission.startsWith('network:') => (
        Icons.language,
        tr('May reach {address}', {'address': permission.substring(8)}),
      ),
      'storage' => (Icons.folder_outlined, tr('May keep data of its own')),
      'file' => (Icons.save_alt, tr('May save files in its own folder')),
      _ => (Icons.security, permission),
    };
    return _Row(
      leading: Icon(
        icon,
        size: 21,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      title: words,
    );
  }
}

/// A dot that beats with the picture while a service answers.
class _Pulse extends ConsumerWidget {
  const _Pulse({required this.color, required this.beats});

  final Color color;
  final bool beats;

  @override
  Widget build(BuildContext context, WidgetRef ref) => RepaintBoundary(
    child: CustomPaint(
      size: const Size.square(26),
      painter: _PulsePainter(ref.watch(shelfMotionProvider), color, beats),
    ),
  );
}

class _PulsePainter extends CustomPainter {
  _PulsePainter(this.motion, this.color, this.beats)
    : super(repaint: beats ? motion : null);

  final ShelfMotion motion;
  final Color color;
  final bool beats;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    if (beats) {
      final beat = (math.sin(motion.picture.clock * 2.6) + 1) / 2;
      canvas.drawCircle(
        center,
        6.5 + 6.5 * beat,
        Paint()..color = color.withValues(alpha: .28 * (1 - beat)),
      );
    }
    canvas.drawCircle(center, 6.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PulsePainter old) =>
      old.motion != motion || old.color != color || old.beats != beats;
}

/// The facts: where it comes from, what it works with and its own name.
class _Details extends StatelessWidget {
  const _Details({required this.item});

  final ShelfItem item;

  @override
  Widget build(BuildContext context) => _Section(
    title: tr('Details'),
    child: ShelfGroup(
      children: [
        if (item.offer case final offer?)
          _Fact(
            name: tr('Repository'),
            value: offer.repository.isEmpty
                ? tr('Built-in repository')
                : offer.repository,
          ),
        _Fact(name: tr('ID'), value: item.id),
      ],
    ),
  );
}

class _Fact extends StatelessWidget {
  const _Fact({required this.name, required this.value});

  final String name;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
          child: Row(
            spacing: 16,
            children: [
              // Long names in large text leave room for the value.
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * .4,
                ),
                child: Text(
                  name,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontSize: 15,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
