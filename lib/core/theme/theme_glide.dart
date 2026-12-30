import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoTheme;
import 'package:flutter/material.dart';

import '../../third_party/mornye/material/theme_reveal.dart';
import '../widgets/page_in_front.dart';

/// [child] in [data] alone. A [Theme] by itself also hands on the Cupertino
/// theme from outside, and all that asks for a theme is rebuilt when that one
/// changes.
Widget _themed(ThemeData data, Widget child) => CupertinoTheme(
  data: MaterialBasedCupertinoThemeData(materialTheme: data),
  child: Theme(data: data, child: child),
);

/// Glides from one theme to the next, such as when the accent follows the
/// cover of a new song.
///
/// Every step rebuilds all that is coloured by the theme. In 15 of them the
/// change is as smooth to the eye as on each frame of a 120 Hz screen, for a
/// quarter of the work.
class ThemeGlide extends StatefulWidget {
  const ThemeGlide({super.key, required this.child});

  static const duration = Duration(milliseconds: 450);
  static const steps = 15;

  final Widget child;

  @override
  State<ThemeGlide> createState() => _ThemeGlideState();
}

class _ThemeGlideState extends State<ThemeGlide>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: ThemeGlide.duration,
  )..addListener(_step);
  ThemeData? _from;
  ThemeData? _to;
  late ThemeData _shown;
  int _at = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = Theme.of(context);
    if (theme == _to) return;
    // While the new theme grows out of the button that chose it, it is there
    // at once under the picture of the old one.
    if (_to == null ||
        ThemeReveal.isRunning.value ||
        MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _shown = theme;
    } else {
      _from = _shown;
      _at = 0;
      _controller.forward(from: 0);
    }
    _to = theme;
  }

  void _step() {
    final at =
        (Curves.easeInOut.transform(_controller.value) * ThemeGlide.steps)
            .round();
    if (at == _at) return;
    setState(() {
      _at = at;
      _shown = at == ThemeGlide.steps
          ? _to!
          : ThemeData.lerp(_from!, _to!, at / ThemeGlide.steps);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _themed(_shown, widget.child);
}

/// Keeps [child] in the theme it has while it is out of sight, and gives it
/// the new one in one go once that has settled, or when it is shown.
class RestingTheme extends StatefulWidget {
  const RestingTheme({super.key, required this.child});

  final Widget child;

  @override
  State<RestingTheme> createState() => _RestingThemeState();
}

class _RestingThemeState extends State<RestingTheme> {
  ThemeData? _shown;
  Timer? _settled;

  @override
  void dispose() {
    _settled?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_shown == null ||
        TickerMode.valuesOf(context).enabled && isPageInFront(context)) {
      _settled?.cancel();
      _shown = theme;
    } else if (theme != _shown) {
      _settled?.cancel();
      _settled = Timer(
        ThemeGlide.duration,
        () => setState(() => _shown = theme),
      );
    }
    return _themed(_shown!, widget.child);
  }
}
