import 'package:flutter/widgets.dart';

/// Whether the page of [context] is the one in front: no sheet, dialog,
/// menu or other page over it.
///
/// Decoration that moves all the time asks this and stands still while it is
/// covered. Drawing it there costs the page on top its smoothness, as glass
/// over it has to be drawn again with it.
bool isPageInFront(BuildContext context) =>
    (ModalRoute.isCurrentOf(context) ?? true) && _InFront.of(context);

/// Tells the pages of the tabs, which have navigators of their own, whether
/// something lies over the whole app. Only the pages that ask are rebuilt.
class ShellInFront extends StatelessWidget {
  const ShellInFront({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      _InFront(value: ModalRoute.isCurrentOf(context) ?? true, child: child);
}

class _InFront extends InheritedWidget {
  const _InFront({required this.value, required super.child});

  final bool value;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_InFront>()?.value ?? true;

  @override
  bool updateShouldNotify(_InFront oldWidget) => value != oldWidget.value;
}
